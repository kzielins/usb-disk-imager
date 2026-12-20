#!/usr/bin/env bash
set -euo pipefail
export XDG_STATE_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)"
PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; BIN="${PKG_DIR}/bin/usb-disk-imager"
log_info() { :; }; log_err() { :; }; run_target() { echo ""; }
echo "[1/8] Version & help..."
"${BIN}" --version | grep >/dev/null "2.3.2"
grep -q "detach_raw_image_on_nas" "${PKG_DIR}/lib/core.sh"
grep -q "UDI_DETACHED" "${PKG_DIR}/bin/usb-disk-imager"
grep -q "MSG_DETACH_ASK_MENU" "${PKG_DIR}/i18n/pl.sh"
grep -q "MSG_DETACH_ASK_MENU" "${PKG_DIR}/bin/usb-disk-imager"
grep -q "noprofile" "${PKG_DIR}/lib/core.sh"
grep -q "DETACH_VERIFY_OK" "${PKG_DIR}/lib/core.sh"
grep -q "PIPELINE_START" "${PKG_DIR}/lib/image-pipeline.sh"
grep -q "Live size" "${PKG_DIR}/bin/udi-status"
test -x "${PKG_DIR}/bin/udi-diag"
"${PKG_DIR}/bin/udi-diag" --help | grep >/dev/null "udi-diag"
# QNAP BusyBox has no mkfifo — pipeline must not require it
if grep -nE '^[^#]*\bmkfifo\b' "${PKG_DIR}/lib/image-pipeline.sh"; then
  echo "FAIL: image-pipeline.sh must not call mkfifo (QNAP)"; exit 1
fi
"${BIN}" --help | grep >/dev/null "usb-disk-imager"
test -x "${PKG_DIR}/bin/udi-status"
"${PKG_DIR}/bin/udi-status" --help | grep >/dev/null "read_bytes"
test -x "${PKG_DIR}/bin/udi-rsync-run"
"${PKG_DIR}/bin/udi-rsync-run" --help | grep >/dev/null "wizard"
"${PKG_DIR}/bin/udi-rsync-run" --help | grep >/dev/null "screen-detach"
"${PKG_DIR}/bin/udi-rsync-run" --help | grep >/dev/null "reattach"
grep -q "screen -S.*-X quit" "${PKG_DIR}/bin/udi-rsync-run"
test -f "${PKG_DIR}/lib/image-pipeline.sh"
test -f "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q "cd ~/src/usb-disk-imager" "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q "git reset --hard origin/main" "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q "./bin/usb-disk-imager --host" "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q "DETACHED\|detach\|screen -r udi-sdc" "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q "udi-status" "${PKG_DIR}/README.md"
grep -q "2.3.2" "${PKG_DIR}/README.md"
grep -q "find " "${PKG_DIR}/bin/udi-mac-boot"
test -x "${PKG_DIR}/bin/udi-mac-boot"
"${PKG_DIR}/bin/udi-mac-boot" --help | grep >/dev/null "udi-mac-boot"
grep -q "mac-boot" "${PKG_DIR}/Makefile"
grep -q "HOWTO-MAC-BOOT" "${PKG_DIR}/README.md"
grep -q "udi-diag" "${PKG_DIR}/docs/HOWTO-MAC-TO-NAS.md"
grep -q 'mkdir -p' "${PKG_DIR}/bin/udi-rsync-run"
# udi-status: parse synthetic progress (real % formula)
TMPJ=$(mktemp -d)
cat > "${TMPJ}/demo.img.zst.progress" << 'P'
# usb-disk-imager progress v1
updated_utc=2026-01-01T00:00:00Z
stage=imaging
device=/dev/sdc
image=/tmp/demo.img.zst
read_bytes=128849018880
total_bytes=512110190592
percent=25
out_bytes=40000000000
rate_bytes_per_sec=52428800
eta_seconds=7200
started_utc=2026-01-01T00:00:00Z
human=25%
P
echo "progress=${TMPJ}/demo.img.zst.progress" > "${TMPJ}/.udi-job"
OUT=$("${PKG_DIR}/bin/udi-status" --host local --dir "${TMPJ}")
echo "${OUT}" | grep >/dev/null "25%"
echo "${OUT}" | grep >/dev/null "read_bytes / total_bytes"
rm -rf "${TMPJ}"
echo "[2/8] Non-interactive dry-run (EN & PL)..."
"${BIN}" --dry-run </dev/null | grep >/dev/null "INDEPENDENT DRY-RUN"
"${BIN}" --lang pl --dry-run </dev/null | grep >/dev/null "INDEPENDENT DRY-RUN"
echo "[3/8] Noise filter & discovery..."
source "${PKG_DIR}/lib/discovery.sh"
FILTERED=$(printf "# comment\ngithub.com\niphone-15-pro\nnas-box\n" | filter_noise_hosts)
echo "${FILTERED}" | grep >/dev/null -x "nas-box"
echo "[4/8] Device syntax guard..."
source "${PKG_DIR}/lib/guards.sh"
if validate_device_syntax "/dev/sda1"; then exit 1; fi
validate_device_syntax "/dev/sdc"
echo "[5/8] RAID, DOM & safe-unmount guards..."
if check_not_system_disk "sda" "md9 : active raid1 sda1[0] sdb1[1]" ""; then exit 1; fi
if check_not_system_disk "sdc" "" "USB DISK MODULE"; then exit 1; fi
check_not_system_disk "sde" "md9 : active raid1 sda1[0]" "RTL9210B"
if safe_unmount_usb_device "/dev/sda" "sda" "internal" "9314"; then exit 1; fi
echo "[6/8] Mounted partition guard..."
if check_not_mounted "/dev/sde" "/dev/sde1 on /mnt/usb type ext4 (rw)"; then exit 1; fi
check_not_mounted "/dev/sdf" "/dev/sde1 on /mnt/usb type ext4 (rw)"
echo "[7/8] Syntax & zero private host/IP leaks..."
bash -n "${BIN}" "${PKG_DIR}/bin/udi-inspect" "${PKG_DIR}/bin/udi-to-qcow2" "${PKG_DIR}/bin/udi-vm-def" "${PKG_DIR}/bin/udi-mac-boot" "${PKG_DIR}/lib/"*.sh "${PKG_DIR}/i18n/"*.sh "${PKG_DIR}/tests/"*.sh "${PKG_DIR}/install.sh"
if grep -rnE "kznas|192\.168\.|100\.95\." "${PKG_DIR}/bin" "${PKG_DIR}/lib" "${PKG_DIR}/i18n"; then exit 1; fi
echo "[8/8] qcow2 (v2.3.0+): options, helpers, inspect, pipeline, converter, mac-boot..."
grep -q 'cat "$(dirname "${pipe}")/qemu-img.sh"' "${PKG_DIR}/lib/core.sh"
grep -q "FORMAT=qcow2" "${PKG_DIR}/lib/image-pipeline.sh"
test -f "${PKG_DIR}/docs/WNIOSKI-QCOW2-QNAP.md"
for t in udi-inspect udi-to-qcow2 udi-vm-def; do test -x "${PKG_DIR}/bin/${t}"; "${PKG_DIR}/bin/${t}" --help | grep >/dev/null "${t}"; done
"${BIN}" --help | grep >/dev/null -- "--image-format"
if "${BIN}" --image-format bogus --dry-run </dev/null >/dev/null 2>&1; then echo "FAIL: bogus --image-format accepted"; exit 1; fi
if command -v qemu-img >/dev/null 2>&1 && command -v sfdisk >/dev/null 2>&1; then
  T=$(mktemp -d)
  truncate -s 64M "${T}/w.img"
  printf 'label: gpt\nstart=2048,size=16384,type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B\nstart=18432,size=32768,type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE\nstart=51200,size=40960,type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7\n' | sfdisk -q "${T}/w.img" >/dev/null
  printf 'NTFS    ' | dd of="${T}/w.img" bs=1 seek=$((51200 * 512 + 3)) conv=notrunc 2>/dev/null
  KV=$("${PKG_DIR}/bin/udi-inspect" --source "${T}/w.img")
  echo "${KV}" | grep -qx "partition_table=GPT"; echo "${KV}" | grep -qx "boot_mode=UEFI"; echo "${KV}" | grep -qx "os_guess=Windows"
  # pipeline qcow2 on a file "device"
  R="${T}/out/t-20260101-000000Z.qcow2.img"; mkdir -p "${T}/out"
  env DEV="${T}/w.img" RPATH="${R}" RSHA="${R}.sha256" RPROG="${R}.progress" RBASE="$(basename "${R}")" COMP=gzip TOTAL=67108864 RDIR="${T}/out" FORMAT=qcow2 CHUNK_MIB=16 \
    bash --noprofile --norc "${PKG_DIR}/lib/image-pipeline.sh" >/dev/null 2>&1
  qemu-img info "${R}" | grep -q "file format: qcow2"
  [ "$(awk '{print $1}' "${R}.sha256")" = "$(sha256sum "${T}/w.img" | awk '{print $1}')" ]
  grep -q "^status=done" "${T}/out/.udi-job"
  # converter: .img.gz + .sha256 -> verified qcow2, dry-run writes nothing, rerun refuses
  mkdir -p "${T}/c"; gzip -c "${T}/w.img" > "${T}/c/d.img.gz"; sha256sum "${T}/w.img" | awk '{print $1 "  d.img.gz"}' > "${T}/c/d.img.gz.sha256"
  "${PKG_DIR}/bin/udi-to-qcow2" --in "${T}/c/d.img.gz" --size-bytes 67108864 >/dev/null
  [ ! -e "${T}/c/d.qcow2.img" ]
  "${PKG_DIR}/bin/udi-to-qcow2" --in "${T}/c/d.img.gz" --size-bytes 67108864 --chunk-mib 16 --execute --yes >/dev/null
  qemu-img info "${T}/c/d.qcow2.img" | grep -q "file format: qcow2"
  if "${PKG_DIR}/bin/udi-to-qcow2" --in "${T}/c/d.img.gz" --size-bytes 67108864 --execute --yes >/dev/null 2>&1; then echo "FAIL: overwrite allowed"; exit 1; fi
  "${PKG_DIR}/bin/udi-vm-def" --image "${T}/c/d.qcow2.img" --nas NAS2 | grep >/dev/null "machine='q35'"
  # mac-boot dry-run writes nothing; --execute --player print creates a local overlay only
  export XDG_STATE_HOME="${T}/state"
  BOOT_DRY=$("${PKG_DIR}/bin/udi-mac-boot" --host local --dir "${T}/c" --image d.qcow2.img --player print)
  echo "${BOOT_DRY}" | grep >/dev/null "DRY-RUN"
  [ ! -e "${T}/state/usb-disk-imager/mac-boot/overlays/d-overlay.qcow2" ]
  BOOT_EX=$("${PKG_DIR}/bin/udi-mac-boot" --host local --dir "${T}/c" --image d.qcow2.img --player print --headless --execute --yes)
  echo "${BOOT_EX}" | grep >/dev/null "READY overlay="
  test -f "${T}/state/usb-disk-imager/mac-boot/overlays/d-overlay.qcow2"
  qemu-img info "${T}/state/usb-disk-imager/mac-boot/overlays/d-overlay.qcow2" | grep -q "backing file"
  # master stays the converted image
  qemu-img info "${T}/c/d.qcow2.img" | grep -q "file format: qcow2"
  chmod -R u+w "${T}"; rm -rf "${T}"
else
  echo "  (skip functional qcow2 tests: qemu-img/sfdisk not installed)"
fi
echo "ALL 8 TEST SUITES PASSED."
