#!/usr/bin/env bash
set -euo pipefail
case "$(uname -s)" in
  Darwin) platform=macos ;;
  Linux) platform=linux ;;
  *) exit 1 ;;
esac

swift --version
count=0
for manifest in */Package.swift; do
  dir=${manifest%/*}
  if [[ -f "$dir/platforms" ]] && ! grep -qw "$platform" "$dir/platforms"; then
    continue
  fi
  echo "::group::$dir"
  (
    cd "$dir"
    version=${SDK_VERSION:-$(jq -er '.pins[] | select(.identity == "nucleus-sdk").state.version' Package.resolved)}
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
    swift package resolve
    if [[ -n "${SDK_VERSION:-}" ]]; then
      swift package resolve nucleus-sdk --version "$version"
    fi
    jq -e --arg version "$version" 'any(.pins[]; .identity == "nucleus-sdk" and .state.version == $version)' Package.resolved
    echo "Building $dir with Nucleus SDK $version"
    swift build --disable-automatic-resolution
    if [[ -d Tests ]]; then
      swift test --disable-automatic-resolution
    fi
  )
  echo "::endgroup::"
  count=$((count + 1))
done
((count > 0)) || { echo "No packages for $platform" >&2; exit 1; }
