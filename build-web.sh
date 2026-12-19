#!/usr/bin/env bash
# Build a static site using only the verified browser SDK and the sample packages.
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
output=$root/web-sites
case "${1:-all}" in
  all) samples=(pelagia orbit-studio field-notes landscape) ;;
  pelagia|orbit-studio|field-notes|landscape) samples=("$1") ;;
  *) echo "Usage: bash build-web.sh [pelagia|orbit-studio|field-notes|landscape|all]" >&2; exit 2 ;;
esac

archive=nucleus-web-0.9.0-preview.2-linux-x86_64.tar.gz
sha256=7ea5cd2b2cb9109e5be101a1d0ebf9378ca428b7a22d1ce8ff6808d10dea245f
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nucleus-web"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$cache"
if [[ ! -f "$cache/$archive" ]]; then
  curl -fLsS --retry 3 "https://github.com/nucleus-os/nucleus/releases/download/web-0.9.0-preview.2/$archive" -o "$work/$archive"
  (cd "$work" && echo "$sha256  $archive" | sha256sum --check)
  mv "$work/$archive" "$cache/$archive"
fi
(cd "$cache" && echo "$sha256  $archive" | sha256sum --check)
tar -xzf "$cache/$archive" -C "$work"
# The browser builder accepts only the SDK number it was made for. It reads the
# requirement and fetches no native package, so a copy of each sample names
# that number and the sample keeps its native one.
for sample in "${samples[@]}"; do
  (
    mkdir -p "$work/samples"
    cp -R "$root/$sample" "$work/samples/$sample"
    cd "$work/samples/$sample"
    rm -rf .build Package.resolved
    sed -i -E '/nucleus-sdk"/s/(\.upToNextMinor\(from: "[^"]*"\)|from: "[^"]*")/exact: "0.9.0"/' Package.swift
    python3 "$work/build.py" --cache "$cache" --output "$output/$sample"
    echo "Built $output/$sample/"
  )
done
