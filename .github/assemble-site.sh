#!/usr/bin/env bash
# Assemble the public site in OUTPUT from the landing page and the built samples.
# Usage: assemble-site.sh BUILT OUTPUT LIVE_URL
set -euo pipefail

built=$1 output=$2 live=${3%/}
root=$(cd "$(dirname "$0")/.." && pwd)
[[ ! -e "$output" ]] || { echo "$output already exists" >&2; exit 1; }
cp -R "$root/site" "$output"
page=$(mktemp)
trap 'rm -f "$page"' EXIT

for manifest in "$root"/*/Package.swift; do
  sample=$(basename "$(dirname "$manifest")")
  grep -Fq "href=\"$sample/\"" "$root/site/index.html" || { echo "Missing link for $sample" >&2; exit 1; }
  cp -R "$built/$sample" "$output/$sample"
  # Pages replaces the whole site, yet browsers may reuse a page for ten
  # minutes. Keep the files the live page names so that page still loads.
  status=$(curl -sSL --compressed --retry 3 -o "$page" -w '%{http_code}' "$live/$sample/")
  if [[ "$status" == 404 ]]; then continue; fi
  [[ "$status" == 200 ]] || { echo "$live/$sample/ returned $status" >&2; exit 1; }
  previous=$(sed -nE 's|.*src="\./([0-9a-f]{64})/site\.js".*|\1|p' "$page")
  [[ -n "$previous" ]] || { echo "$live/$sample/ names no build" >&2; exit 1; }
  if [[ -d "$output/$sample/$previous" ]]; then continue; fi
  mkdir "$output/$sample/$previous"
  for file in site.js app.wasm; do
    curl -fsSL --compressed --retry 3 -o "$output/$sample/$previous/$file" "$live/$sample/$previous/$file"
  done
  echo "Kept $sample build $previous"
done
