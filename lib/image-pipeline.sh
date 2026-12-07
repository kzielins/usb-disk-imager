#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Runs ON the machine that can read the block device (usually the NAS).
# Env (required): DEV RPATH RSHA RPROG RBASE COMP TOTAL RDIR [DEVICE_LABEL]
# Env (optional, v2.3.0): FORMAT=stream|qcow2 (default stream)  QCOW2_COMP=zlib|zstd (default zlib)
#                         VERIFY=content|none (default content)   CHUNK_MIB=256
#
# QNAP BusyBox often has NO mkfifo — do NOT use named pipes.
# FORMAT=stream (legacy): dd | tee >(sha256sum) | zstd/gzip   (bash process substitution)
#   Progress: percent = bytes read from device (/proc/<dd>/fdinfo) / TOTAL
# FORMAT=qcow2 (v2.3.0): internally compressed qcow2 that QNAP Virtualization Station
#   can boot WITHOUT unpacking. qemu-img cannot read a pipe, so this is 3 stages:
#   1) qemu-img convert -c reads the device directly  (USB read #1, progress from -p)
#   2) dd | sha256sum of the raw device                 (USB read #2 — same .sha256 as before)
#   3) sha256 of the qcow2 guest content (chunked qemu-img dd, no USB read) == stage 2
#   Trade-off: ~2x USB read time instead of a single pass, but no fifo/nbd/temp-space needed.
#   The source device is opened read-only by qemu-img (it is a convert SOURCE) and by dd.
#   Needs lib/qemu-img.sh functions: usb-disk-imager uploads "lib/qemu-img.sh + this file"
#   as one script; when run from a checkout we source the sibling file.
#
# Important: resolve final image path (zst vs gz) BEFORE starting the monitor,
# otherwise .udi-job and *.progress point at different files and udi-status
# shows a stale 0% forever while the real .img.gz grows.
set -eu
set -o pipefail 2>/dev/null || true

: "${DEV:?}" "${RPATH:?}" "${RSHA:?}" "${RPROG:?}" "${RBASE:?}" "${COMP:?}" "${TOTAL:?}" "${RDIR:?}"
DEVICE_LABEL="${DEVICE_LABEL:-${DEV}}"
FORMAT="${FORMAT:-stream}"; QCOW2_COMP="${QCOW2_COMP:-zlib}"; VERIFY="${VERIFY:-content}"; CHUNK_MIB="${CHUNK_MIB:-256}"
STAGE_NAME="imaging"
STARTED_UTC="${STARTED_UTC:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
JOB_FILE="${JOB_FILE:-$(dirname "${RPATH}")/.udi-job}"

mkdir -p "${RDIR}"
echo "PIPELINE_START $(date -u +%Y-%m-%dT%H:%M:%SZ) DEV=${DEV} COMP=${COMP} RPATH=${RPATH}"

if ! [ -r "${DEV}" ]; then
  echo "ERROR: cannot read ${DEV} (Permission denied?). Use admin/root." >&2
  exit 1
fi

if [ -z "${BASH_VERSION:-}" ]; then
  echo "ERROR: image-pipeline.sh must run under bash (not sh/ash)." >&2
  exit 1
fi

if [ "${FORMAT}" = "qcow2" ]; then
  if ! declare -F udi_find_qemu_img >/dev/null 2>&1; then
    _here="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || echo .)"
    # shellcheck disable=SC1091
    [ -f "${_here}/qemu-img.sh" ] && . "${_here}/qemu-img.sh"
  fi
  if declare -F udi_find_qemu_img >/dev/null 2>&1 && udi_find_qemu_img; then
    echo "Using qemu-img: ${QEMU_IMG_BIN} (${QEMU_IMG_VERSION})${QEMU_IMG_LD:+ LD_LIBRARY_PATH=${QEMU_IMG_LD}}"
  else
    echo "WARN: qemu-img not found on this host — falling back to stream image (.img.zst/.img.gz)."
    FORMAT=stream
    case "${RPATH}" in *.qcow2.img) RPATH="${RPATH%.qcow2.img}.img.zst" ;; esac
    RSHA="${RPATH}.sha256"; RPROG="${RPATH}.progress"; RBASE="$(basename "${RPATH}")"
  fi
fi
if [ "${FORMAT}" = "qcow2" ] && [ -e "${RPATH}" ]; then
  echo "ERROR: refusing to overwrite existing image: ${RPATH}" >&2
  exit 1
fi

# Prefer real zstd binary if present on QTS (often missing from PATH for non-login shells).
find_zstd() {
  local c
  for c in zstd /usr/bin/zstd /usr/local/bin/zstd /opt/bin/zstd /share/CACHEDEV1_DATA/.qpkg/*/bin/zstd; do
    if command -v "${c}" >/dev/null 2>&1; then command -v "${c}"; return 0; fi
    if [ -x "${c}" ]; then printf '%s\n' "${c}"; return 0; fi
  done
  return 1
}

ZSTD_BIN=""
USE_ZSTD=0
if [ "${FORMAT}" = "qcow2" ]; then
  COMP="qcow2-${QCOW2_COMP}"
elif [ "${COMP}" = "zstd" ]; then
  if ZSTD_BIN=$(find_zstd); then
    USE_ZSTD=1
    echo "Using zstd: ${ZSTD_BIN}"
  else
    echo "WARN: zstd not found — falling back to gzip (.img.gz)."
    COMP=gzip
  fi
fi

if [ "${FORMAT}" != "qcow2" ] && [ "${USE_ZSTD}" -ne 1 ]; then
  case "${RPATH}" in
    *.zst) RPATH="${RPATH%.zst}.gz" ;;
    *.gz) ;;
    *) RPATH="${RPATH}.gz" ;;
  esac
  RSHA="${RPATH}.sha256"
  RPROG="${RPATH}.progress"
  RBASE="$(basename "${RPATH}")"
  COMP=gzip
fi

human_bytes() {
  awk -v b="$1" 'BEGIN { printf "%.1f" , b/1024/1024/1024 }'
}

out_bytes() {
  if [ -f "${RPATH}" ]; then wc -c < "${RPATH}" 2>/dev/null | tr -d ' '; else echo 0; fi
}

write_prog() {
  local pos="$1" pct="$2" stage="$3" eta="${4:-}" rate="${5:-}"
  local ob now human
  ob="$(out_bytes)"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  human=$(printf "%s%% | %s/%s GiB read | out %s GiB | stage=%s" \
    "${pct}" "$(human_bytes "${pos}")" "$(human_bytes "${TOTAL}")" "$(human_bytes "${ob}")" "${stage}")
  if [ -n "${eta}" ] && [ "${eta}" -ge 0 ] 2>/dev/null; then
    human="${human} | ETA ${eta}s"
  fi
  cat > "${RPROG}" << PROG
# usb-disk-imager progress v1 — percent = read_bytes/total_bytes (block device)
updated_utc=${now}
stage=${stage}
device=${DEVICE_LABEL}
image=${RPATH}
read_bytes=${pos}
total_bytes=${TOTAL}
percent=${pct}
out_bytes=${ob}
rate_bytes_per_sec=${rate}
eta_seconds=${eta}
started_utc=${STARTED_UTC}
compressor=${COMP}
format=${FORMAT}
human=${human}
PROG
  printf "%s\n" "${human}" >&2
}

write_job() {
  cat > "${JOB_FILE}" << JOB
# usb-disk-imager active job — used by bin/udi-status --dir
device=${DEVICE_LABEL}
image=${RPATH}
progress=${RPROG}
sha256=${RSHA}
total_bytes=${TOTAL}
started_utc=${STARTED_UTC}
compressor=${COMP}
format=${FORMAT}
status=running
JOB
}

find_dd_pid() {
  local p cmd
  for p in /proc/[0-9]*; do
    [ -r "${p}/cmdline" ] || continue
    cmd=$(tr '\0' ' ' < "${p}/cmdline" 2>/dev/null || true)
    case "${cmd}" in
      dd\ if="${DEV}"*|dd\ if=${DEV}\ *|dd\ if=${DEV}|*dd\ if="${DEV}"*|*"dd if=${DEV}"*)
        basename "${p}"; return 0 ;;
    esac
    # BusyBox sometimes shows only "dd" — match open fd to our device if possible
    if [ -L "${p}/fd/0" ]; then
      local tgt
      tgt=$(readlink "${p}/fd/0" 2>/dev/null || true)
      case "${tgt}" in
        "${DEV}"|"${DEV}"*) basename "${p}"; return 0 ;;
      esac
    fi
  done
  return 1
}

monitor_dd() {
  local pid="$1"
  local pos=0 pct=0 prev_pos=0 prev_ts rate eta now_ts dt
  prev_ts=$(date +%s)
  while kill -0 "${pid}" 2>/dev/null; do
    if [ -r "/proc/${pid}/fdinfo/0" ]; then
      pos=$(awk '/^pos:/ {print $2; exit}' "/proc/${pid}/fdinfo/0" 2>/dev/null || echo "${pos}")
    fi
    pct=0
    if [ "${TOTAL}" -gt 0 ] 2>/dev/null; then
      pct=$((pos * 100 / TOTAL))
      [ "${pct}" -gt 100 ] && pct=100
    fi
    now_ts=$(date +%s)
    dt=$((now_ts - prev_ts))
    rate=0
    eta=""
    if [ "${dt}" -gt 0 ]; then
      rate=$(( (pos - prev_pos) / dt ))
      if [ "${rate}" -gt 0 ] && [ "${TOTAL}" -gt "${pos}" ]; then
        eta=$(( (TOTAL - pos) / rate ))
      fi
    fi
    prev_pos="${pos}"
    prev_ts="${now_ts}"
    write_prog "${pos}" "${pct}" "${STAGE_NAME}" "${eta}" "${rate}"
    sleep 5
  done
}

# Background progress AFTER final RPATH/RPROG are known.
monitor_loop() {
  local dd_pid="" i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    if dd_pid=$(find_dd_pid); then
      echo "MONITOR dd_pid=${dd_pid}"
      monitor_dd "${dd_pid}"
      return 0
    fi
    sleep 1
  done
  echo "WARN: dd pid not found — heartbeats use out_bytes only (percent stays 0 until done)"
  while true; do
    write_prog "0" "0" "${STAGE_NAME}" "" "0"
    sleep 5
  done
}

# qemu-img -p progress "(12.34/100%)" -> read_bytes estimate for the .progress file
monitor_qemu() {
  local pid="$1" qlog="$2" p pct pos prev_pos=0 prev_ts now_ts dt rate eta
  prev_ts=$(date +%s)
  while kill -0 "${pid}" 2>/dev/null; do
    p=$(tr '\r' '\n' < "${qlog}" 2>/dev/null | sed -n 's/.*(\([0-9.]*\)\/100%).*/\1/p' | tail -n1)
    p="${p:-0}"; pct="${p%%.*}"; pct="${pct:-0}"
    pos=$(awk -v t="${TOTAL}" -v p="${p}" 'BEGIN { printf "%.0f", t * p / 100 }')
    now_ts=$(date +%s); dt=$((now_ts - prev_ts)); rate=0; eta=""
    if [ "${dt}" -gt 0 ]; then
      rate=$(( (pos - prev_pos) / dt ))
      if [ "${rate}" -gt 0 ] && [ "${TOTAL}" -gt "${pos}" ]; then eta=$(( (TOTAL - pos) / rate )); fi
    fi
    prev_pos="${pos}"; prev_ts="${now_ts}"
    write_prog "${pos}" "${pct}" "qcow2-convert" "${eta}" "${rate}"
    sleep 5
  done
}

write_job
write_prog "0" "0" "start" "" "0"

rc=0
if [ "${FORMAT}" = "qcow2" ]; then
  QLOG="${RPATH}.qemu-img.log"
  COMP_OPT=""
  if qimg_supports_compression_type "${QCOW2_COMP}"; then COMP_OPT="-o compression_type=${QCOW2_COMP}"
  elif qimg_supports_compression_type zlib; then COMP_OPT="-o compression_type=zlib"; echo "WARN: ${QCOW2_COMP} unsupported by this qemu-img — using zlib"
  else echo "INFO: qemu-img without compression_type option (QEMU < 5.1) — default zlib compression"; fi
  echo "STAGE 1/3 qcow2-convert: qemu-img convert -p -f raw -O qcow2 -c ${COMP_OPT} ${DEV} ${RPATH}"
  # shellcheck disable=SC2086
  qimg convert -p -f raw -O qcow2 -c ${COMP_OPT} "${DEV}" "${RPATH}" > "${QLOG}" 2>&1 &
  qpid=$!
  monitor_qemu "${qpid}" "${QLOG}" &
  mon_pid=$!
  wait "${qpid}" || rc=$?
  kill "${mon_pid}" 2>/dev/null || true; wait "${mon_pid}" 2>/dev/null || true
  tail -n 3 "${QLOG}" 2>/dev/null | tr '\r' '\n' | tail -n 2 || true
  if [ "${rc}" -eq 0 ]; then
    echo "STAGE 2/3 sha256: dd if=${DEV} | sha256sum  (raw source hash, second USB read)"
    STAGE_NAME="sha256"
    monitor_loop &
    mon_pid=$!
    dd if="${DEV}" bs=4M 2>/dev/null | sha256sum | awk -v f="${RBASE}" '{print $1 "  " f}' > "${RSHA}" || rc=$?
    kill "${mon_pid}" 2>/dev/null || true; wait "${mon_pid}" 2>/dev/null || true
  fi
  if [ "${rc}" -eq 0 ] && [ "${VERIFY}" = "content" ]; then
    echo "STAGE 3/3 verify: sha256(qcow2 guest content) == raw source (chunk ${CHUNK_MIB} MiB temp in ${RDIR})"
    write_prog "${TOTAL}" "100" "qcow2-verify" "" "0"
    raw_sha=$(awk '{print $1; exit}' "${RSHA}")
    con_sha=$(qimg_stream_content "${RPATH}" qcow2 "${RDIR}" $(( CHUNK_MIB * 1048576 )) | sha256sum | awk '{print $1}') || rc=$?
    if [ "${rc}" -eq 0 ] && [ "${con_sha}" = "${raw_sha}" ]; then
      echo "VERIFY_OK content_sha256=${con_sha}"
      printf '%s  %s\n# sha256 of the GUEST-VISIBLE raw content (== source disk), not of the qcow2 file bytes\n' "${con_sha}" "${RBASE}" > "${RPATH}.content-sha256.txt"
    else
      echo "VERIFY_FAIL raw=${raw_sha} qcow2_content=${con_sha:-error}" >&2
      rc=1
    fi
  fi
  [ "${rc}" -eq 0 ] && chmod a-w "${RPATH}" 2>/dev/null || true
else
monitor_loop &
mon_pid=$!

if [ "${USE_ZSTD}" -eq 1 ]; then
  dd if="${DEV}" bs=4M 2>/dev/null \
    | tee >(sha256sum | awk -v f="${RBASE}" '{print $1 "  " f}' > "${RSHA}") \
    | "${ZSTD_BIN}" -T0 -3 -f -o "${RPATH}"
  rc=$?
else
  dd if="${DEV}" bs=4M 2>/dev/null \
    | tee >(sha256sum | awk -v f="${RBASE}" '{print $1 "  " f}' > "${RSHA}") \
    | gzip -6 > "${RPATH}"
  rc=$?
fi

kill "${mon_pid}" 2>/dev/null || true
wait "${mon_pid}" 2>/dev/null || true
fi

final_pos="${TOTAL}"
[ "${TOTAL}" -gt 0 ] || final_pos="$(out_bytes)"
write_prog "${final_pos}" "100" "done" "0" "0"
if [ "${rc}" -eq 0 ]; then
  sed -i.bak 's/^status=running$/status=done/' "${JOB_FILE}" 2>/dev/null || \
    printf "%s\n" "$(grep -v '^status=' "${JOB_FILE}" 2>/dev/null; echo status=done)" > "${JOB_FILE}"
  rm -f "${JOB_FILE}.bak" 2>/dev/null || true
else
  sed -i.bak 's/^status=running$/status=failed/' "${JOB_FILE}" 2>/dev/null || true
  rm -f "${JOB_FILE}.bak" 2>/dev/null || true
fi
[ "${rc}" -eq 0 ] || exit "${rc}"
ob="$(out_bytes)"
if [ "${ob}" -lt 1024 ]; then
  echo "ERROR: output image is tiny (${ob} bytes) — imaging likely failed." >&2
  exit 1
fi
echo "PIPELINE_DONE $(date -u +%Y-%m-%dT%H:%M:%SZ) out_bytes=${ob} rc=${rc}"
exit 0
