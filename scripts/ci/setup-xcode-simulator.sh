#!/usr/bin/env bash
set -euo pipefail

CI_CONFIG_FILE="${CI_CONFIG_FILE:-.github/ci-config.env}"
if [[ -f "$CI_CONFIG_FILE" ]]; then
  # Load defaults without overriding explicit caller environment variables.
  while IFS='=' read -r key raw_value; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    value="${raw_value%\"}"
    value="${value#\"}"
    if [[ -z "${!key:-}" ]]; then
      export "$key=$value"
    fi
  done < "$CI_CONFIG_FILE"
fi

DEVICE_NAME="${CI_DEVICE_NAME:-iPhone 18 Pro}"
DIAGNOSTICS_PATH="${CI_DIAGNOSTICS_PATH:-artifacts/logs/simulator-diagnostics.txt}"
MODE="boot-simulator"
DOWNLOAD_IOS_PLATFORM="${CI_DOWNLOAD_IOS_PLATFORM:-0}"
export DEVICE_NAME

usage() {
  cat <<'USAGE'
Usage: scripts/ci/setup-xcode-simulator.sh [--boot-simulator|--prepare-ui-tests|--unit-tests|--xcode-only] [--download-ios-platform]

  --boot-simulator        Select Xcode, verify an iOS runtime, and boot CI_DEVICE_NAME.
  --prepare-ui-tests      Build UI tests, boot simulator, and wait for iOS 27.2 wallpaper prewarm.
  --unit-tests            Select Xcode, resolve simulator UDID, and compile app + UI tests without booting.
  --xcode-only            Select Xcode and run first launch setup only.
  --download-ios-platform Download the iOS platform if no runtime is installed.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --boot-simulator)
      MODE="boot-simulator"
      ;;
    --prepare-ui-tests)
      MODE="prepare-ui-tests"
      ;;
    --unit-tests)
      MODE="unit-tests"
      ;;
    --xcode-only)
      MODE="xcode-only"
      ;;
    --download-ios-platform)
      DOWNLOAD_IOS_PLATFORM="1"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

print_diagnostics() {
  mkdir -p "$(dirname "$DIAGNOSTICS_PATH")"
  {
    echo "::group::Xcode and simulator diagnostics"
    xcodebuild -version || true
    xcrun simctl list runtimes || true
    xcrun simctl list devicetypes || true
    xcrun simctl list devices || true
    echo "::endgroup::"
  } | tee "$DIAGNOSTICS_PATH"
}

trap print_diagnostics ERR

run_with_timeout() {
  local seconds="$1"
  shift

  "$@" &
  local pid=$!

  (
    sleep "$seconds"
    kill -TERM "$pid" 2>/dev/null || true
  ) >/dev/null 2>&1 &
  local watchdog=$!

  local status=0
  wait "$pid" || status=$?
  kill "$watchdog" 2>/dev/null || true
  wait "$watchdog" 2>/dev/null || true

  if [[ "$status" -eq 143 ]]; then
    echo "Command timed out after ${seconds}s: $*" >&2
  fi

  return "$status"
}

wait_for_wallpaper_prewarm() {
  local udid="$1"
  local runtime_id="$2"
  # On fresh hosted iOS 27.2 devices, wallpaper generation starts several
  # minutes after SpringBoard is ready. During that burst even app launch
  # notifications can miss XCTest's deadline. Observe it before running tests.
  if [[ "${GITHUB_ACTIONS:-}" == "true" && "$runtime_id" == *iOS-27-2 ]]; then
    echo "Waiting for first-boot wallpaper generation"
    local predicate='process == "PosterBoard" AND category == "Prewarm" AND eventMessage CONTAINS "Prewarm is complete"'
    local deadline=$((SECONDS + 840))
    while true; do
      if run_with_timeout 45 xcrun simctl spawn "$udid" log show --last 20m \
          --style compact --predicate "$predicate" | grep 'Prewarm is complete'; then
        break
      fi
      if (( SECONDS >= deadline )); then
        # A cached simulator may have nothing to generate. A private log
        # message must never be required for the test suite to execute.
        echo "::warning::No wallpaper completion event observed, proceeding with booted simulator"
        break
      fi
      sleep 20
    done
  fi
}

# Standard and Duo-only runtimes can report the same OS version.
select_ios_runtime() {
  xcrun simctl list runtimes -j | ruby -rjson -e '
    sdk_version = Gem::Version.new(ENV.fetch("IOS_SIMULATOR_RUNTIME_VERSION"))
    sdk_release = sdk_version.segments.first(2)
    runtimes = JSON.parse(STDIN.read).fetch("runtimes", [])
    device = ENV.fetch("DEVICE_NAME")
    ios = runtimes.select { |runtime|
      runtime["platform"] == "iOS" &&
        runtime["isAvailable"] != false &&
        Gem::Version.new(runtime.fetch("version")).segments.first(2) == sdk_release &&
        runtime.fetch("supportedDeviceTypes", []).any? { |type| type["name"] == device }
    }
    abort("No iOS #{sdk_version} simulator runtime supports #{device}") if ios.empty?
    puts ios.sort_by { |runtime| Gem::Version.new(runtime.fetch("version")) }.last.fetch("identifier")
  '
}

XCODE_VERSION="${CI_XCODE_VERSION:-}"

if [[ -n "$XCODE_VERSION" ]]; then
  XCODE_MAJOR="${XCODE_VERSION%%.*}"
  shopt -s nullglob
  candidates=(
    "/Applications/Xcode_${XCODE_VERSION}.app"
    "/Applications/Xcode_${XCODE_VERSION}"*.app
    "/Applications/Xcode-${XCODE_VERSION}.app"
    "/Applications/Xcode-${XCODE_VERSION}"*.app
    "/Applications/Xcode_${XCODE_MAJOR}_beta"*.app
  )
  if [[ -d "/Applications/Xcode-beta.app" ]]; then
    candidates+=("/Applications/Xcode-beta.app")
  fi
  shopt -u nullglob

  matched_candidates=()
  for candidate in "${candidates[@]}"; do
    if [[ ! -d "$candidate" ]]; then
      continue
    fi

    candidate_output="$({
      DEVELOPER_DIR="$candidate/Contents/Developer" xcodebuild -version 2>/dev/null || true
    })"
    candidate_version="$(awk '$1 == "Xcode" { print $2; exit }' <<<"$candidate_output")"
    if [[ "$candidate_version" != "$XCODE_VERSION" ]]; then
      echo "Ignoring Xcode candidate $candidate (reports ${candidate_version:-unknown}; expected $XCODE_VERSION)." >&2
      continue
    fi

    candidate_build="$(awk '$1 == "Build" { print $3; exit }' <<<"$candidate_output")"
    matched_candidates+=("${candidate_build:-0}|$candidate")
  done

  if [[ ${#matched_candidates[@]} -eq 0 ]]; then
    echo "Requested Xcode $XCODE_VERSION is not installed on this runner." >&2
    echo "Checked: ${candidates[*]}" >&2
    exit 1
  fi

  # Several seeds of the same Xcode version can coexist on beta-season runner
  # images. Prefer the newest build because App Store Connect only accepts
  # uploads from the latest seed.
  selected_xcode="$(
    printf '%s\n' "${matched_candidates[@]}" |
      sort -t'|' -k1,1 |
      tail -1 |
      cut -d'|' -f2-
  )"
  echo "Selected Xcode $selected_xcode (newest of ${#matched_candidates[@]} matching candidate(s))."

  sudo xcode-select -s "$selected_xcode/Contents/Developer"
fi

echo "::group::Selected Xcode"
xcode-select -p
xcodebuild -version
echo "::endgroup::"

run_with_timeout 300 sudo xcodebuild -runFirstLaunch

if [[ "$MODE" == "xcode-only" ]]; then
  if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "CI_DESTINATION=generic/platform=iOS Simulator" >> "$GITHUB_ENV"
  fi
  exit 0
fi

IOS_SIMULATOR_SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)"
export IOS_SIMULATOR_SDK_VERSION
IOS_SIMULATOR_RUNTIME_VERSION="${CI_IOS_RUNTIME_VERSION:-$IOS_SIMULATOR_SDK_VERSION}"
export IOS_SIMULATOR_RUNTIME_VERSION

if RUNTIME_ID="$(select_ios_runtime)"; then
  echo "An iOS $IOS_SIMULATOR_RUNTIME_VERSION simulator runtime is already installed (SDK $IOS_SIMULATOR_SDK_VERSION)."
else
  if [[ "$DOWNLOAD_IOS_PLATFORM" == "1" ]]; then
    echo "No iOS $IOS_SIMULATOR_RUNTIME_VERSION simulator runtime found; downloading iOS platform."
    run_with_timeout 900 xcodebuild -downloadPlatform iOS
    RUNTIME_ID="$(select_ios_runtime)"
  else
    echo "No compatible iOS $IOS_SIMULATOR_RUNTIME_VERSION runtime for $DEVICE_NAME on this runner image." >&2
    echo "Set CI_DOWNLOAD_IOS_PLATFORM=1 or pass --download-ios-platform to allow an on-runner download." >&2
    exit 1
  fi
fi

export RUNTIME_ID

DEVICE_TYPE_ID="$(
  xcrun simctl list devicetypes -j | ruby -rjson -e '
    name = ENV.fetch("DEVICE_NAME")
    device = JSON.parse(STDIN.read).fetch("devicetypes", []).find { |item| item["name"] == name }
    abort("Simulator device type not found: #{name}") unless device
    puts device.fetch("identifier")
  '
)"

DEVICE_UDID="$(
  xcrun simctl list devices -j | ruby -rjson -e '
    name = ENV.fetch("DEVICE_NAME")
    runtime = ENV.fetch("RUNTIME_ID")
    devices = JSON.parse(STDIN.read).fetch("devices", {}).fetch(runtime, [])
    device = devices.find { |item| item["name"] == name && item["isAvailable"] != false }
    puts device.fetch("udid") if device
  '
)"

if [[ -z "$DEVICE_UDID" ]]; then
  DEVICE_UDID="$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE_ID" "$RUNTIME_ID")"
fi

# Keep the compiler and a cold simulator from competing for runner memory.
if [[ "$MODE" == "prepare-ui-tests" ]]; then
  mkdir -p artifacts/logs
  build_dir="${RUNNER_TEMP:-$PWD/artifacts}/HackersUITests"
  # Only functional UI results are consumed here. Leave module coverage unchanged.
  xcodebuild build-for-testing -enableCodeCoverage NO -derivedDataPath "$build_dir" -project Hackers.xcodeproj -scheme Hackers \
    -destination "platform=iOS Simulator,id=$DEVICE_UDID" \
    -onlyUsePackageVersionsFromResolvedFile \
    -only-testing:HackersUITests 2>&1 | tee artifacts/logs/build-ui-tests.log
elif [[ "$MODE" == "unit-tests" ]]; then
  mkdir -p artifacts/logs
  build_dir="${RUNNER_TEMP:-$PWD/artifacts}/HackersAppTests"
  # Compiles Hackers.app, Action Extension, Widgets, HackersAppTests, and HackersUITests in one pass.
  xcodebuild build-for-testing -enableCodeCoverage NO -derivedDataPath "$build_dir" -project Hackers.xcodeproj -scheme Hackers \
    -destination "platform=iOS Simulator,id=$DEVICE_UDID" \
    -onlyUsePackageVersionsFromResolvedFile 2>&1 | tee artifacts/logs/build-app-tests.log
fi

if [[ "$MODE" == "unit-tests" ]]; then
  if [[ -n "${GITHUB_ENV:-}" ]]; then
    plans=("$build_dir"/Build/Products/Hackers_*iphonesimulator*.xctestrun)
    if [[ ${#plans[@]} -ne 1 || ! -f "${plans[0]}" ]]; then
      echo "Expected one simulator test plan in $build_dir/Build/Products" >&2
      ls -la "$build_dir/Build/Products" >&2 || true
      exit 1
    fi
    echo "CI_APP_TEST_PLAN=${plans[0]}" >> "$GITHUB_ENV"
    echo "CI_DEVICE_UDID=$DEVICE_UDID" >> "$GITHUB_ENV"
    echo "CI_RUNTIME_ID=$RUNTIME_ID" >> "$GITHUB_ENV"
    echo "CI_DESTINATION=platform=iOS Simulator,id=$DEVICE_UDID" >> "$GITHUB_ENV"
  fi
  exit 0
fi

# bootstatus -b starts a stopped device and waits for the system UI. A
# simulator that missed this deadline must fail setup, not the first UI test.
echo "Preparing $DEVICE_NAME ($DEVICE_UDID), $RUNTIME_ID"
mkdir -p "$(dirname "$DIAGNOSTICS_PATH")"
{
  sysctl hw.ncpu hw.memsize
  df -h .
  run_with_timeout 600 xcrun simctl bootstatus "$DEVICE_UDID" -b || exit $?

  if [[ "$MODE" == "prepare-ui-tests" ]]; then
    if [[ "${CI_DISABLE_POSTERBOARD:-0}" == "1" ]]; then
      echo "Disabling PosterBoard on $DEVICE_UDID (skipping wallpaper prewarm wait)"
      if xcrun simctl spawn "$DEVICE_UDID" launchctl disable user/foreground/com.apple.PosterBoard && \
         xcrun simctl spawn "$DEVICE_UDID" launchctl bootout user/foreground/com.apple.PosterBoard; then
        echo "PosterBoard disabled on $DEVICE_UDID"
      else
        echo "::warning::Failed to disable PosterBoard on $DEVICE_UDID; falling back to wallpaper prewarm wait"
        wait_for_wallpaper_prewarm "$DEVICE_UDID" "$RUNTIME_ID"
      fi
    else
      wait_for_wallpaper_prewarm "$DEVICE_UDID" "$RUNTIME_ID"
    fi
  fi
} 2>&1 | tee "${DIAGNOSTICS_PATH%.txt}-boot.txt"

if [[ -n "${GITHUB_ENV:-}" ]]; then
  if [[ "$MODE" == "prepare-ui-tests" ]]; then
    plans=("$build_dir"/Build/Products/Hackers_*iphonesimulator*.xctestrun)
    if [[ ${#plans[@]} -ne 1 || ! -f "${plans[0]}" ]]; then
      echo "Expected one simulator test plan in $build_dir/Build/Products" >&2
      ls -la "$build_dir/Build/Products" >&2 || true
      exit 1
    fi
    echo "CI_UI_TEST_PLAN=${plans[0]}" >> "$GITHUB_ENV"
  fi
  echo "CI_DEVICE_UDID=$DEVICE_UDID" >> "$GITHUB_ENV"
  echo "CI_RUNTIME_ID=$RUNTIME_ID" >> "$GITHUB_ENV"
  echo "CI_DESTINATION=platform=iOS Simulator,id=$DEVICE_UDID" >> "$GITHUB_ENV"
fi
