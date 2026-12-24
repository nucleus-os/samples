#!/usr/bin/env bash
# Read-only qualification. Never call the Pages assembly or deploy workflow.
set -euo pipefail
[[ $(nucleus --version --json | jq -r .version | tr -d '\r') == "$EXPECTED_CLI" ]]
target=$PLATFORM
if [[ $PLATFORM == proton ]]; then target=windows; fi
args=(--platform "$target" --sdk "$SDK" --trust-sdk "$TRUST" --json)
if [[ $PLATFORM == proton ]]; then
  args+=(--proton)
  export XWIN_ACCEPT_LICENSE=1
fi
if [[ $PLATFORM == android ]]; then
  export JAVA_HOME="$JAVA_HOME_17_X64"
  export PATH="$JAVA_HOME/bin:$PATH"
fi
{
  echo "### $PLATFORM — $SDK"
  echo "Samples $GITHUB_SHA, CLI $EXPECTED_CLI, candidate $EXPECTED_ID"
  echo '| App | Build | Launch | Capture | Interaction |'
  echo '| --- | --- | --- | --- | --- |'
} >> "$GITHUB_STEP_SUMMARY"

if [[ $PLATFORM == web ]] && compgen -G '/dev/dri/renderD*' >/dev/null; then
  npm install --prefix "$RUNNER_TEMP/browser" --no-save --ignore-scripts --no-audit --no-fund playwright-core@1.66.1
  export NODE_PATH="$RUNNER_TEMP/browser/node_modules"
fi

check_app() (
  set -euo pipefail
  cd "$1"
  name=$1
  dir="$RUNNER_TEMP/check-$PLATFORM-$name"
  mkdir "$dir"
  built=failed
  launch='no display or device'
  capture='unavailable'
  interaction=untested
  trap 'echo "| $name | $built | $launch | $capture | $interaction |" >> "$GITHUB_STEP_SUMMARY"' EXIT
  case $PLATFORM in
    android) nucleus doctor "${args[@]}" --yes ;;
    proton)
      # The hosted VM can cross-compile even without a render node.
      if ! nucleus doctor "${args[@]}" --yes > "$dir/doctor.json"; then
        cat "$dir/doctor.json"
        jq -e 'any(.checks[]; .name == "toolchain" and .path != null)
               and all(.checks[]; .name == "gpu" or .problem == null)' "$dir/doctor.json"
      fi ;;
    web) args+=(--output "$dir/site") ;;
  esac
  nucleus build "${args[@]}" | tee "$dir/build.json"
  jq -e --arg id "candidate-$EXPECTED_ID" '.sdk == $id' "$dir/build.json"
  built=passed
  if [[ $PLATFORM == proton ]]; then
    launch='Vulkan and D3D12 unavailable without GPU'
    if compgen -G '/dev/dri/renderD*' >/dev/null; then
      for backend in vulkan direct3d12; do
        launch="$backend failed"
        nucleus run "${args[@]}" --graphics "$backend" --check --capture "$dir/$backend.png" |
          jq -e '.presented == true'
        test -s "$dir/$backend.png"
      done
      launch='Vulkan and D3D12 passed'
      capture=passed
    fi
  fi
  if [[ $PLATFORM == web ]] && compgen -G '/dev/dri/renderD*' >/dev/null; then
    launch=failed
    nucleus run --platform web --sdk "$SDK" --trust-sdk "$TRUST" --json --check --capture "$dir/web.png" |
      jq -e '.presented == true'
    launch=passed
    test -s "$dir/web.png"
    capture=passed
    interaction=failed
    node ../.github/check-web.cjs "$name" "$dir/site" "$(command -v google-chrome || command -v chromium)"
    interaction=passed
  fi
)

failed=0
for name in cape-solis field-notes landscape orbit-studio pelagia ui-basics; do
  echo "::group::$name"
  # Run each subshell with errexit active and collect every failure.
  set +e
  check_app "$name"
  status=$?
  set -e
  if (( status != 0 )); then failed=1; fi
  echo '::endgroup::'
done
git diff --exit-code HEAD -- '*/Package.swift' '*/Package.resolved'
exit "$failed"
