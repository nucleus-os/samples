#!/usr/bin/env bash
# Build a static site using only the verified browser SDK and the sample packages.
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
output=$root/web-sites
cd "$root"
selected=${1:-all}
if [[ "$selected" != all && (! "$selected" =~ ^[a-z0-9-]+$ || ! -f "$selected/Package.swift") ]]; then
  echo "Usage: bash build-web.sh [sample-directory|all]" >&2
  exit 2
fi
for manifest in */Package.swift; do
  sample=${manifest%/*}
  [[ "$selected" == all || "$selected" == "$sample" ]] || continue
  (
    cd "$root/$sample"
    nucleus build --platform web --output "$output/$sample"
  )
done
