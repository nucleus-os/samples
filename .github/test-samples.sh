#!/usr/bin/env bash
set -euo pipefail
swift --version
for manifest in */Package.swift; do
  dir=${manifest%/*}
  echo "::group::$dir"
  (
    cd "$dir"
    version=$(jq -er '.pins[] | select(.identity == "nucleus-sdk").state.version' Package.resolved)
    version=${version%$'\r'}
    # Check the author's actual SwiftPM requirement before any tag override.
    swift package dump-package | jq -e --arg pin "$version" '
      [.dependencies[].sourceControl[]? | select(.identity == "nucleus-sdk")] |
      length == 1 and .[0].requirement == {exact: [$pin]} and
      .[0].location.remote[0].urlString == "https://github.com/nucleus-os/nucleus-sdk"'
    version=${SDK_VERSION:-$version}
    # A version, or a preview of one such as 0.0.4-gestures.1.
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9a-z-]+\.[0-9]+)?$ ]]
    if [[ -n "${SDK_VERSION:-}" ]]; then
      # A sample's requirement can stop before a breaking version. A run for
      # one version tests it anyway, in a checkout nobody keeps.
      sed -i.bak -E "/nucleus-sdk\"/s/exact: \"[^\"]*\"/exact: \"$version\"/" Package.swift
      swift package resolve
    fi
    jq -e --arg version "$version" 'any(.pins[]; .identity == "nucleus-sdk" and .state.version == $version)' Package.resolved
    echo "Building $dir with Nucleus SDK $version"
    swift build --disable-automatic-resolution
    if [[ -d Tests ]]; then
      swift test --disable-automatic-resolution
    fi
  )
  echo "::endgroup::"
done
