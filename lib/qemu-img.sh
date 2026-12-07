#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Locate a usable qemu-img (plain Linux, QNAP Virtualization Station, container).
# Self-contained on purpose: this file is also EMBEDDED (copied verbatim) into
# lib/image-pipeline.sh, bin/udi-to-qcow2 and bin/udi-inspect, because those run
# alone on the NAS (uploaded to /tmp or piped over SSH). Keep it bash-3.2 safe.
#
# QNAP Virtualization Station ships qemu-img under /QVS (symlink to .qpkg/QKVM).
# On recent QTS it needs LD_LIBRARY_PATH=/QVS/usr/lib:/QVS/usr/lib64 or it fails
# with "libgnutls.so.30: cannot open shared object file" (community reports).
# We set LD_LIBRARY_PATH ONLY for qemu-img calls (never globally) so other QTS
# binaries are not affected.
#
# Globals set by udi_find_qemu_img: QEMU_IMG_BIN, QEMU_IMG_LD, QEMU_IMG_VERSION
# shellcheck disable=SC2034
QEMU_IMG_BIN=""; QEMU_IMG_LD=""; QEMU_IMG_VERSION=""
udi_find_qemu_img() {
  local c root ld ver
  [ "${UDI_NO_QEMU_IMG:-0}" = "1" ] && return 1   # test hook / force legacy stream images
  for c in "${UDI_QEMU_IMG:-}" qemu-img /usr/bin/qemu-img /usr/local/bin/qemu-img /QVS/usr/bin/qemu-img /share/*/.qpkg/QKVM/usr/bin/qemu-img; do
    [ -n "${c}" ] || continue
    case "${c}" in
      */*) [ -x "${c}" ] || continue ;;
      *) c="$(command -v "${c}" 2>/dev/null || true)"; [ -n "${c}" ] || continue ;;
    esac
    ld=""
    if ver="$("${c}" --version 2>/dev/null | head -n1)" && [ -n "${ver}" ]; then :; else
      root="${c%/usr/bin/qemu-img}"
      [ "${root}" != "${c}" ] || continue
      ld="${root}/usr/lib:${root}/usr/lib64"
      ver="$(LD_LIBRARY_PATH="${ld}" "${c}" --version 2>/dev/null | head -n1 || true)"
      [ -n "${ver}" ] || continue
    fi
    QEMU_IMG_BIN="${c}"; QEMU_IMG_LD="${ld}"; QEMU_IMG_VERSION="${ver}"
    return 0
  done
  return 1
}
# Run qemu-img with the library path it needs (if any).
qimg() {
  if [ -n "${QEMU_IMG_LD}" ]; then LD_LIBRARY_PATH="${QEMU_IMG_LD}" "${QEMU_IMG_BIN}" "$@"; else "${QEMU_IMG_BIN}" "$@"; fi
}
# Probe whether this qemu-img accepts -o compression_type=<algo> (QEMU >= 5.1; zstd also needs build support).
# Uses a throw-away 1 MiB image in a private temp dir that we create and remove ourselves.
qimg_supports_compression_type() {
  local algo="$1" d rc=1
  d="$(mktemp -d "${TMPDIR:-/tmp}/udi-qprobe.XXXXXX" 2>/dev/null)" || return 1
  if qimg create -q -f qcow2 -o "compression_type=${algo}" "${d}/probe.qcow2" 1M >/dev/null 2>&1; then rc=0; fi
  rm -f "${d}/probe.qcow2"; rmdir "${d}" 2>/dev/null || true
  return "${rc}"
}
# Virtual size (bytes) of an image file. Parses the human line
# "virtual size: 64 MiB (67108864 bytes)" (same shape in old and new QEMU;
# JSON is avoided because nested "children" also carry a virtual-size).
qimg_virtual_size() {
  qimg info "$@" 2>/dev/null | awk '/^virtual size:/ { if (match($0, /\([0-9]+ bytes\)/)) { s = substr($0, RSTART + 1, RLENGTH - 8); print s; exit } }'
}
# Stream the GUEST-VISIBLE content of an image into stdout, chunk by chunk, using
# only small temp files in <tmpdir> (qemu-img cannot write raw to a pipe).
# Handles both 'qemu-img dd' count semantics seen in the wild:
#   - QEMU (tested 10.0): count is an absolute END block (skip=i count=i+1)
#   - plain dd semantics: count is a length (skip=i count=1)
# Each chunk size is verified; any mismatch aborts (rc!=0).
qimg_stream_content() {
  local img="$1" fmt="$2" tmpdir="$3" chunk="${4:-268435456}" vs n i want got c
  vs="$(qimg_virtual_size "${img}")"; [ -n "${vs}" ] && [ "${vs}" -gt 0 ] || { echo "ERROR: cannot read virtual size of ${img}" >&2; return 1; }
  n=$(( (vs + chunk - 1) / chunk )); i=0
  while [ "${i}" -lt "${n}" ]; do
    want="${chunk}"; [ $(( (i + 1) * chunk )) -gt "${vs}" ] && want=$(( vs - i * chunk ))
    c="${tmpdir}/.udi-chunk.$$.${i}"
    [ -e "${c}" ] && { echo "ERROR: temp chunk exists, refusing to overwrite: ${c}" >&2; return 1; }
    qimg dd -f "${fmt}" -O raw bs="${chunk}" skip="${i}" count=$(( i + 1 )) if="${img}" of="${c}" >/dev/null 2>&1 || true
    got="$(wc -c < "${c}" 2>/dev/null | tr -d ' ' || echo 0)"
    if [ "${got:-0}" != "${want}" ]; then
      rm -f "${c}"
      qimg dd -f "${fmt}" -O raw bs="${chunk}" skip="${i}" count=1 if="${img}" of="${c}" >/dev/null 2>&1 || true
      got="$(wc -c < "${c}" 2>/dev/null | tr -d ' ' || echo 0)"
    fi
    if [ "${got:-0}" != "${want}" ]; then
      rm -f "${c}"; echo "ERROR: chunk ${i} size ${got} != ${want} (qemu-img dd)" >&2; return 1
    fi
    cat "${c}" || { rm -f "${c}"; return 1; }
    rm -f "${c}"
    i=$(( i + 1 ))
  done
}
