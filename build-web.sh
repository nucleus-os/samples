#!/usr/bin/env bash
# Build a static site using only the verified browser SDK and the sample packages.
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
output=$root/web-sites
case "${1:-all}" in
  all) samples=(cape-solis pelagia orbit-studio field-notes landscape) ;;
  cape-solis|pelagia|orbit-studio|field-notes|landscape) samples=("$1") ;;
  *) echo "Usage: bash build-web.sh [cape-solis|pelagia|orbit-studio|field-notes|landscape|all]" >&2; exit 2 ;;
esac

for sample in "${samples[@]}"; do
  (
    cd "$root/$sample"
    nucleus build --platform web --output "$output/$sample"
  )
done
