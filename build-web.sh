#!/usr/bin/env bash
# Build a static site using only the verified browser SDK and the sample packages.
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
output=$root/web-sites
case "${1:-all}" in
  all) samples=(pelagia orbit-studio field-notes) ;;
  pelagia|orbit-studio|field-notes) samples=("$1") ;;
  *) echo "Usage: bash build-web.sh [pelagia|orbit-studio|field-notes|all]" >&2; exit 2 ;;
esac

archive=nucleus-web-0.9.0-preview.1-linux-x86_64.tar.gz
sha256=ceca4b4c8d418b68f7485710633033adf13def5c7ef74cee0bfa7255039fce4d
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nucleus-web"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$cache"
if [[ ! -f "$cache/$archive" ]]; then
  curl -fLsS --retry 3 "https://github.com/nucleus-os/nucleus/releases/download/web-0.9.0-preview.1/$archive" -o "$work/$archive"
  (cd "$work" && echo "$sha256  $archive" | sha256sum --check)
  mv "$work/$archive" "$cache/$archive"
fi
(cd "$cache" && echo "$sha256  $archive" | sha256sum --check)
tar -xzf "$cache/$archive" -C "$work"
for sample in "${samples[@]}"; do
  (
    cd "$root/$sample"
    python3 "$work/build.py" --cache "$cache" --output "$output/$sample"
    echo "Built $output/$sample/"
  )
done
