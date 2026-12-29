#!/usr/bin/env bash
set -euo pipefail

DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
DELETE_PARTS=0
[[ "${1:-}" == "--delete-parts" ]] && { DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; DELETE_PARTS=1; }
[[ "${2:-}" == "--delete-parts" ]] && DELETE_PARTS=1

cd "$DIR"
shopt -s nullglob
FIRST_PARTS=(*.part-00)
shopt -u nullglob

if [[ "${#FIRST_PARTS[@]}" -eq 0 ]]; then
  echo "No *.part-00 files found in $DIR."
  exit 0
fi

for first in "${FIRST_PARTS[@]}"; do
  base="${first%.part-00}"
  parts=("${base}".part-*)
  echo "==> Merging ${#parts[@]} part(s) -> $base"
  cat "${parts[@]}" > "$base"
done

if [[ -f UNSPLIT_SHA256SUMS ]]; then
  sha256sum -c --ignore-missing UNSPLIT_SHA256SUMS
fi

if [[ "$DELETE_PARTS" == "1" ]]; then
  for first in "${FIRST_PARTS[@]}"; do
    rm -f "${first%.part-00}".part-*
  done
fi
echo "==> Merge complete."
