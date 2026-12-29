#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BOOT_PART="${BOOT_PART:-boot}"
ROOT_PART="${ROOT_PART:-userdata}"
BOOT_IMG="${BOOT_IMG:-$SCRIPT_DIR/boot.img}"
ROOTFS_IMG="${ROOTFS_IMG:-$SCRIPT_DIR/lmde-pipa-rootfs.img}"
ROOTFS_ZST="${ROOTFS_IMG}.zst"
TEST_BOOT=0
ASSUME_YES=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --test-boot) TEST_BOOT=1; shift ;;
    --yes|-y) ASSUME_YES=1; shift ;;
    *) echo "ERROR: Unknown arg: $1" >&2; exit 1 ;;
  esac
done

command -v fastboot >/dev/null 2>&1 || { echo "ERROR: fastboot not found." >&2; exit 1; }
PRODUCT_OUT="$(fastboot getvar product 2>&1 || true)"
echo "$PRODUCT_OUT"
printf '%s\n' "$PRODUCT_OUT" | grep -qi pipa || { echo "ERROR: Device is not pipa." >&2; exit 1; }

if [[ "$TEST_BOOT" == "1" ]]; then
  fastboot boot "$BOOT_IMG"
  exit 0
fi

if [[ ! -f "$ROOTFS_IMG" && ! -f "$ROOTFS_ZST" && -f "$ROOTFS_ZST.part-00" ]]; then
  chmod +x "$SCRIPT_DIR/merge-parts.sh"
  "$SCRIPT_DIR/merge-parts.sh" "$SCRIPT_DIR"
fi
if [[ ! -f "$ROOTFS_IMG" && -f "$ROOTFS_ZST" ]]; then
  zstd -d -f -o "$ROOTFS_IMG" "$ROOTFS_ZST"
fi

echo "Flashing $BOOT_IMG -> $BOOT_PART and $ROOTFS_IMG -> $ROOT_PART (WIPES $ROOT_PART!)"
if [[ "$ASSUME_YES" != "1" ]]; then
  read -r -p "Type YES to flash: " CONFIRM
  [[ "$CONFIRM" == "YES" ]] || { echo "Aborted."; exit 0; }
fi

fastboot flash "$BOOT_PART" "$BOOT_IMG"
fastboot flash "$ROOT_PART" "$ROOTFS_IMG"
fastboot reboot
