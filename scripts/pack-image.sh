#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/out}"
ZSTD_LEVEL="${ZSTD_LEVEL:-19}"
ENABLE_SPLIT="${ENABLE_SPLIT:-1}"
SPLIT_SIZE="${SPLIT_SIZE:-1900M}"

BOOT_IMG="$WORK_DIR/base/boot.img"
ROOTFS_IMG="$WORK_DIR/lmde-pipa-rootfs.img"

[[ -f "$BOOT_IMG" ]] || { echo "ERROR: Missing $BOOT_IMG" >&2; exit 1; }
[[ -f "$ROOTFS_IMG" ]] || { echo "ERROR: Missing $ROOTFS_IMG" >&2; exit 1; }

mkdir -p "$OUT_DIR"

echo "==> Checking and minimizing ext4 image..."
e2fsck -f -y "$ROOTFS_IMG" >/dev/null || { rc=$?; (( rc < 4 )) || exit "$rc"; }
resize2fs -M "$ROOTFS_IMG"

cp -f "$BOOT_IMG" "$OUT_DIR/boot.img"
echo "==> Compressing with zstd -${ZSTD_LEVEL}..."
zstd -T0 -"$ZSTD_LEVEL" -f -o "$OUT_DIR/lmde-pipa-rootfs.img.zst" "$ROOTFS_IMG"

for log in installed-packages.txt missing-packages.txt dpkg-l.txt; do
  [[ -f "$WORK_DIR/logs/$log" ]] && cp -f "$WORK_DIR/logs/$log" "$OUT_DIR/$log"
done

rm -f "$OUT_DIR/UNSPLIT_SHA256SUMS"
if [[ "$ENABLE_SPLIT" == "1" ]]; then
  MAX_BYTES="$(numfmt --from=iec "$SPLIT_SIZE")"
  SZ="$(stat -c%s "$OUT_DIR/lmde-pipa-rootfs.img.zst")"
  if (( SZ > MAX_BYTES )); then
    echo "==> Splitting lmde-pipa-rootfs.img.zst into ${SPLIT_SIZE} parts..."
    (
      cd "$OUT_DIR"
      sha256sum lmde-pipa-rootfs.img.zst > UNSPLIT_SHA256SUMS
      split -b "$SPLIT_SIZE" -d -a 2 lmde-pipa-rootfs.img.zst lmde-pipa-rootfs.img.zst.part-
      rm -f lmde-pipa-rootfs.img.zst
    )
    cp -f "$SCRIPT_DIR/merge-parts.sh" "$OUT_DIR/merge-parts.sh"
    chmod +x "$OUT_DIR/merge-parts.sh"
  fi
fi

for helper in flash.sh flash.cmd; do
  [[ -f "$SCRIPT_DIR/$helper" ]] && cp -f "$SCRIPT_DIR/$helper" "$OUT_DIR/$helper"
done
[[ -f "$OUT_DIR/flash.sh" ]] && chmod +x "$OUT_DIR/flash.sh"

(
  cd "$OUT_DIR"
  rm -f SHA256SUMS
  sha256sum -- * > SHA256SUMS
)
ls -lh "$OUT_DIR"
