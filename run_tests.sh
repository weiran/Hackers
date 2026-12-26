#!/bin/bash

# Script to run unit tests for Hackers iOS app modules via the unified UnitTests test plan.
# Usage: ./run_tests.sh [options] [modules...]
#
# Options:
#   -v, --verbose    Show detailed output
#   -h, --help       Show this help message
#
# Examples:
#   ./run_tests.sh                           # Run all unit test targets in one build
#   ./run_tests.sh -v                        # Verbose output
#   ./run_tests.sh Domain Data               # Run specific module test targets

set -e

INTERRUPTED=false
CURRENT_CHILD_PID=""
CURRENT_FIFO=""

on_interrupt() {
    echo
    print_status $YELLOW "🛑 Caught interrupt. Cleaning up..."
    if [ -n "$CURRENT_CHILD_PID" ]; then
        kill -INT "$CURRENT_CHILD_PID" 2>/dev/null || true
        for kid in $(pgrep -P "$CURRENT_CHILD_PID" 2>/dev/null); do
            kill -INT "$kid" 2>/dev/null || true
        done
        sleep 0.5
        kill -TERM "$CURRENT_CHILD_PID" 2>/dev/null || true
        for kid in $(pgrep -P "$CURRENT_CHILD_PID" 2>/dev/null); do
            kill -TERM "$kid" 2>/dev/null || true
        done
        sleep 0.5
        kill -KILL "$CURRENT_CHILD_PID" 2>/dev/null || true
        for kid in $(pgrep -P "$CURRENT_CHILD_PID" 2>/dev/null); do
            kill -KILL "$kid" 2>/dev/null || true
        done
    fi
    if [ -n "$CURRENT_FIFO" ]; then
        rm -f "$CURRENT_FIFO"
        CURRENT_FIFO=""
    fi
    INTERRUPTED=true
}

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

print_status() {
    local color=$1
    local message=$2
    echo -e "${color}${message}${NC}"
}

trap on_interrupt INT TERM

resolve_default_destination() {
    if [ -n "${DESTINATION:-}" ]; then
        printf '%s' "$DESTINATION"
        return
    fi
    if [ -n "${CI_DEVICE_UDID:-}" ]; then
        printf 'platform=iOS Simulator,id=%s' "$CI_DEVICE_UDID"
        return
    fi
    if [ -n "${CI_DESTINATION:-}" ]; then
        printf '%s' "$CI_DESTINATION"
        return
    fi
    local detected=""
    if command -v xcrun >/dev/null 2>&1; then
        detected="$(xcrun simctl list devices available -j 2>/dev/null | /usr/bin/python3 -c '
import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
candidates = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    ver = tuple(int(n) for n in re.findall(r"\d+", runtime))
    for d in devices:
        if not d.get("isAvailable", True):
            continue
        name = d.get("name", "")
        m = re.fullmatch(r"iPhone (\d+) Pro", name)
        if m:
            candidates.append((ver, int(m.group(1)), name))
if candidates:
    candidates.sort()
    print(candidates[-1][2])
' 2>/dev/null || true)"
    fi
    printf 'platform=iOS Simulator,name=%s' "${detected:-iPhone 17 Pro}"
}

CALLER_DIR="$(pwd)"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOLVED_DESTINATION="$(resolve_default_destination)"
VERBOSE=false

ALL_MODULES=(
    "Domain:DomainTests"
    "Networking:NetworkingTests"
    "Data:DataTests"
    "Shared:SharedTests"
    "DesignSystem:DesignSystemTests"
    "Authentication:AuthenticationTests"
    "Feed:FeedTests"
    "Comments:CommentsTests"
    "Settings:SettingsTests"
)

print_help() {
    cat << EOF
Hackers iOS App Test Runner

USAGE:
    ./run_tests.sh [OPTIONS] [MODULES...]

OPTIONS:
    -v, --verbose    Show detailed xcodebuild output and test details
    -h, --help       Show this help message

MODULES:
    App             App-hosted unit tests (HackersAppTests)
    Domain          Domain layer tests
    Networking      Network manager tests
    Data            Data layer tests
    Shared          Shared utilities tests
    DesignSystem    Design system tests
    Authentication  Authentication feature tests
    Feed            Feed feature tests
    Comments        Comments feature tests
    Settings        Settings feature tests
EOF
}

parse_test_failures() {
    local output_file=$1

    if grep -qE "(^|[[:space:]])✘ |failed after [0-9.]+ seconds with [0-9]+ issue|recorded an issue at|✘ Test run with [0-9]+ tests .* failed" "$output_file"; then
        print_status $RED "   📋 Failed Swift Tests:"
        grep -E '^✘ Test ".*" failed after' "$output_file" | \
        sed -E 's/^✘ Test "([^"]+)".*/\1/' | while read -r test_name; do
            [ -z "$test_name" ] && continue
            print_status $RED "      • $test_name"
            local rec_line
            rec_line=$(grep -F "✘ Test \"$test_name\" recorded an issue at" "$output_file" | head -1 || true)
            if [[ $rec_line =~ recorded\ an\ issue\ at\ ([^:]+):([0-9]+) ]]; then
                print_status $PURPLE "        └─ ${BASH_REMATCH[1]}:${BASH_REMATCH[2]}"
            fi
        done

        if ! grep -qE '^✘ Test ".*" failed after' "$output_file"; then
            grep -E '^✘ Test ".*" recorded an issue at' "$output_file" | while read -r line; do
                if [[ $line =~ ✘[[:space:]]*Test[[:space:]]*\"([^\"]+)\" ]]; then
                    print_status $RED "      • ${BASH_REMATCH[1]}"
                fi
                if [[ $line =~ recorded\ an\ issue\ at\ ([^:]+):([0-9]+) ]]; then
                    print_status $PURPLE "        └─ ${BASH_REMATCH[1]}:${BASH_REMATCH[2]}"
                fi
            done
        fi
    fi

    if grep -q "Test Case.*failed" "$output_file"; then
        print_status $RED "   📋 Failed XCTests:"
        grep "Test Case.*failed" "$output_file" | while read -r line; do
            if [[ $line =~ Test\ Case\ \'([^\']+)\'.*failed ]]; then
                print_status $RED "      • ${BASH_REMATCH[1]}"
            fi
        done
    fi

    if grep -qE "[^[:space:]]+:[0-9]+:[0-9]+:[[:space:]]*error:" "$output_file"; then
        print_status $RED "   🔨 Compilation Errors:"
        grep -E "[^[:space:]]+:[0-9]+:[0-9]+:[[:space:]]*error:" "$output_file" | head -5 | while read -r line; do
            if [[ $line =~ ([^:]+):([0-9]+):[0-9]+:\ error:\ (.+) ]]; then
                print_status $RED "      • $(basename "${BASH_REMATCH[1]}"):${BASH_REMATCH[2]} - ${BASH_REMATCH[3]}"
            fi
        done
    fi

    if grep -qE "BUILD FAILED|TEST FAILED" "$output_file"; then
        local failure_context
        failure_context=$(grep -A 3 -B 1 "BUILD FAILED\|TEST FAILED" "$output_file" | head -10)
        if [ -n "$failure_context" ]; then
            print_status $RED "   💥 Build/Test Failure Context:"
            echo "$failure_context" | sed 's/^/      /' | head -3
        fi
    fi
}

extract_individual_tests() {
    local output_file=$1

    grep -E "✔ Test \".*\" passed after" "$output_file" | while read -r line; do
        if [[ $line =~ ✔[[:space:]]*Test[[:space:]]*\"([^\"]+)\"[[:space:]]*passed ]]; then
            print_status $GREEN "   ✅ ${BASH_REMATCH[1]}"
        fi
    done

    grep -E "✘ Test \".*\" failed after" "$output_file" | while read -r line; do
        if [[ $line =~ ✘[[:space:]]*Test[[:space:]]*\"([^\"]+)\"[[:space:]]*failed ]]; then
            print_status $RED "   ❌ ${BASH_REMATCH[1]}"
        fi
    done

    grep -E "Test Case '.*' (passed|failed)" "$output_file" | while read -r line; do
        if [[ $line =~ Test\ Case\ \'([^\']+)\'.*passed ]]; then
            print_status $GREEN "   ✅ ${BASH_REMATCH[1]}"
        elif [[ $line =~ Test\ Case\ \'([^\']+)\'.*failed ]]; then
            print_status $RED "   ❌ ${BASH_REMATCH[1]}"
        fi
    done
}

target_for_module() {
    local module_name=$1
    for entry in "${ALL_MODULES[@]}"; do
        IFS=':' read -r name target <<< "$entry"
        if [ "$name" = "$module_name" ]; then
            echo "$target"
            return 0
        fi
    done
    return 1
}

MODULES_TO_RUN=()
RUN_APP_TESTS=false
EXPLICIT_MODULES=false
while [[ $# -gt 0 ]]; do
    case $1 in
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -h|--help)
            print_help
            exit 0
            ;;
        App)
            EXPLICIT_MODULES=true
            RUN_APP_TESTS=true
            shift
            ;;
        *)
            if target_for_module "$1" >/dev/null; then
                EXPLICIT_MODULES=true
                MODULES_TO_RUN+=("$1")
            else
                print_status $RED "Error: Unknown module '$1'"
                print_status $YELLOW "Available modules: App, Domain, Networking, Data, Shared, DesignSystem, Authentication, Feed, Comments, Settings"
                exit 1
            fi
            shift
            ;;
    esac
done

TARGET_FILTERS=()
if [ "$EXPLICIT_MODULES" = false ]; then
    LABEL="UnitTests"
    RUN_APP_TESTS=true
    for entry in "${ALL_MODULES[@]}"; do
        IFS=':' read -r name target <<< "$entry"
        MODULES_TO_RUN+=("$name")
        TARGET_FILTERS+=("$target")
    done
elif [ ${#MODULES_TO_RUN[@]} -gt 0 ]; then
    if [ ${#MODULES_TO_RUN[@]} -eq 1 ]; then
        LABEL="${MODULES_TO_RUN[0]}"
    else
        LABEL="${MODULES_TO_RUN[*]}"
    fi
    for module_name in "${MODULES_TO_RUN[@]}"; do
        TARGET_FILTERS+=("$(target_for_module "$module_name")")
    done
fi

DISPLAY_MODULES=("${MODULES_TO_RUN[@]}")
if [ "$RUN_APP_TESTS" = true ]; then
    DISPLAY_MODULES+=("App")
fi

echo
print_status $CYAN "🚀 Hackers iOS Test Runner"
print_status $BLUE "📱 Destination: ${RESOLVED_DESTINATION}"
print_status $BLUE "📊 Mode: $([ "$VERBOSE" = true ] && echo "Verbose" || echo "Quiet")"
print_status $BLUE "📦 Modules: ${DISPLAY_MODULES[*]}"
echo

validate_bundle_path() {
    local path="$1"
    local var_name="$2"
    if [[ "$path" != /* ]]; then
        path="$CALLER_DIR/$path"
    fi
    if [[ "$path" != *.xcresult ]]; then
        print_status $RED "Error: ${var_name} must end with .xcresult (got: $path)" >&2
        exit 2
    fi
    printf '%s' "$path"
}

run_xcodebuild_suite() {
    local suite_label="$1"
    local work_dir="$2"
    local bundle_path="$3"
    shift 3

    local expected_targets=()
    while [[ $# -gt 0 && "$1" != "--" ]]; do
        expected_targets+=("$1")
        shift
    done
    shift # consume "--"
    local cmd_args=("$@")

    local temp_output
    temp_output=$(mktemp)
    local start_time
    start_time=$(date +%s)

    if [[ -e "$bundle_path" ]]; then
        rm -rf "$bundle_path"
    fi
    mkdir -p "$(dirname "$bundle_path")"

    print_status $YELLOW "🧪 Testing ${suite_label}..."

    pushd "$work_dir" >/dev/null
    local exit_code=0
    if [ "$VERBOSE" = true ]; then
        CURRENT_FIFO="$(mktemp -u)"
        mkfifo "$CURRENT_FIFO"
        tee "$temp_output" < "$CURRENT_FIFO" &
        local tee_pid=$!
        xcodebuild "${cmd_args[@]}" > "$CURRENT_FIFO" 2>&1 &
        local child_pid=$!
        CURRENT_CHILD_PID=$child_pid
        if wait "$child_pid"; then
            exit_code=0
        else
            exit_code=$?
        fi
        wait "$tee_pid" 2>/dev/null || true
        rm -f "$CURRENT_FIFO"
        CURRENT_FIFO=""
    else
        xcodebuild "${cmd_args[@]}" > "$temp_output" 2>&1 &
        local child_pid=$!
        CURRENT_CHILD_PID=$child_pid
        if wait "$child_pid"; then
            exit_code=0
        else
            exit_code=$?
        fi
    fi
    popd >/dev/null
    CURRENT_CHILD_PID=""

    local end_time
    end_time=$(date +%s)
    local duration=$((end_time - start_time))

    local has_swift_fail=1
    local has_xctest_fail=1
    local has_compilation_error=1
    local has_pass_summary=1
    local has_process_crash=1
    local has_target_mismatch=1
    local target_mismatch_message=""
    if grep -qE "(^|[[:space:]])✘ |failed after [0-9.]+ seconds with [0-9]+ issue|recorded an issue at|✘ Test run with [0-9]+ tests .* failed" "$temp_output"; then
        has_swift_fail=0
    fi
    if grep -qE "Test (Case|Suite) .*failed|Executed [0-9]+ tests?, with [1-9][0-9]* failures?|Executed [0-9]+ tests?, with [0-9]+ failures?.*\([1-9][0-9]* unexpected\)" "$temp_output"; then
        has_xctest_fail=0
    fi
    if grep -qE "[^[:space:]]+:[0-9]+:[0-9]+:[[:space:]]*error:" "$temp_output"; then
        has_compilation_error=0
    fi
    if grep -qE "✔ Test run with [1-9][0-9]* tests? .* passed" "$temp_output" || \
       grep -qE "Executed [1-9][0-9]* tests?, with 0 failures" "$temp_output"; then
        has_pass_summary=0
    fi
    if [ "${exit_code:-0}" -ge 128 ] || grep -qiE "segmentation fault|abort trap|bus error|trace/bpt trap|killed:|crashed" "$temp_output"; then
        has_process_crash=0
    fi

    if [ -d "$bundle_path" ]; then
        if ! target_mismatch_message="$(
            xcrun xcresulttool get test-results tests --path "$bundle_path" --compact | \
            python3 -c '
import json, sys
expected = set(sys.argv[1:])
root = json.load(sys.stdin)
bundles = {}

def count_cases(node):
    passed = failed = 0
    if isinstance(node, dict):
        if node.get("nodeType") == "Test Case":
            if node.get("result") == "Passed":
                passed += 1
            else:
                failed += 1
        for v in node.values():
            p, f = count_cases(v)
            passed += p
            failed += f
    elif isinstance(node, list):
        for v in node:
            p, f = count_cases(v)
            passed += p
            failed += f
    return passed, failed

def visit(node):
    if isinstance(node, dict):
        if node.get("nodeType") == "Unit test bundle":
            name = node.get("name", "")
            p, f = count_cases(node)
            prev_p, prev_f = bundles.get(name, (0, 0))
            bundles[name] = (prev_p + p, prev_f + f)
            return
        for v in node.values():
            visit(v)
    elif isinstance(node, list):
        for v in node:
            visit(v)

visit(root)
missing = sorted(t for t in expected if bundles.get(t, (0, 0))[0] == 0)
failed_bundles = sorted(t for t, (_, f) in bundles.items() if f > 0)
if missing:
    raise SystemExit(f"Missing or empty unit test target(s) in result bundle: {missing!r} (found: {sorted(bundles)})")
if failed_bundles:
    raise SystemExit(f"Failed unit test target(s) in result bundle: {failed_bundles!r}")
' "${expected_targets[@]}" 2>&1
        )"; then
            has_target_mismatch=0
        fi
    elif [ ${#expected_targets[@]} -gt 1 ]; then
        local positive_summaries
        positive_summaries=$(grep -cE "✔ Test run with [1-9][0-9]* tests? .* passed|Executed [1-9][0-9]* tests?, with 0 failures" "$temp_output" || true)
        if [ "${positive_summaries:-0}" -lt "${#expected_targets[@]}" ]; then
            has_target_mismatch=0
            target_mismatch_message="Expected at least ${#expected_targets[@]} positive target summaries (${expected_targets[*]}), found ${positive_summaries:-0}"
        fi
    fi

    if [ "${exit_code:-0}" -ne 0 ]; then
        exit_code=1
    fi
    if [ $has_swift_fail -eq 0 ] || [ $has_xctest_fail -eq 0 ] || \
       [ $has_compilation_error -eq 0 ] || [ $has_process_crash -eq 0 ] || \
       [ $has_pass_summary -ne 0 ] || [ $has_target_mismatch -eq 0 ]; then
        exit_code=1
    fi

    if [ "$INTERRUPTED" = true ]; then
        rm -f "$temp_output"
        echo "================================================================"
        print_status $YELLOW "🛑 Test run interrupted by user"
        echo "================================================================"
        exit 130
    fi

    if [ "${exit_code:-0}" -eq 0 ]; then
        local swift_summaries swift_summary_count test_summary total_swift_tests
        swift_summaries=$(grep -E "✔ Test run with [1-9][0-9]* tests? .* passed" "$temp_output" || true)
        swift_summary_count=$(printf '%s\n' "$swift_summaries" | grep -c "✔ Test run" || true)
        test_summary=$(grep -E "Executed [1-9][0-9]* tests?, with 0 failures|✔ Test run with [1-9][0-9]* tests? .* passed" "$temp_output" | tail -1 || true)

        if [ "${swift_summary_count:-0}" -gt 1 ]; then
            total_swift_tests=$(printf '%s\n' "$swift_summaries" | awk '{ for (i=1; i<=NF; i++) if ($i=="with") { sum += $(i+1); break } } END { print sum }')
            print_status $GREEN "✅ ${suite_label} - ${total_swift_tests} tests passed across ${swift_summary_count} targets (${duration}s)"
        elif [ -n "$swift_summaries" ]; then
            print_status $GREEN "✅ ${suite_label} - $(printf '%s\n' "$swift_summaries" | tail -1) (${duration}s)"
        elif [ -n "$test_summary" ]; then
            print_status $GREEN "✅ ${suite_label} - $test_summary (${duration}s)"
        else
            print_status $GREEN "✅ ${suite_label} tests passed (${duration}s)"
        fi

        if [ "$VERBOSE" = false ]; then
            extract_individual_tests "$temp_output"
        fi
        rm -f "$temp_output"
        return 0
    else
        print_status $RED "❌ ${suite_label} tests failed (${duration}s)"
        if [ "$VERBOSE" = false ]; then
            extract_individual_tests "$temp_output"
        fi
        parse_test_failures "$temp_output"
        if [ $has_process_crash -eq 0 ]; then
            print_status $RED "   💥 xcodebuild crashed or was terminated unexpectedly"
        fi
        if [ $has_target_mismatch -eq 0 ] && [ -n "$target_mismatch_message" ]; then
            print_status $RED "   🎯 Target verification failed: $target_mismatch_message"
        fi
        if [ "$VERBOSE" = false ]; then
            print_status $RED "   🔍 Last few lines of output:"
            tail -10 "$temp_output" | sed 's/^/      /'
        fi
        rm -f "$temp_output"
        return 1
    fi
}

OVERALL_STATUS=0

if [ ${#MODULES_TO_RUN[@]} -gt 0 ]; then
    RESULT_BUNDLE_PATH="$(validate_bundle_path "${UNIT_TEST_RESULT_BUNDLE_PATH:-$BASE_DIR/artifacts/xcresults/Hackers-UnitTests.xcresult}" "UNIT_TEST_RESULT_BUNDLE_PATH")"
    xcodebuild_args=(
        test
        -scheme HackersPackages-Package
        -destination "$RESOLVED_DESTINATION"
        -onlyUsePackageVersionsFromResolvedFile
        -resultBundlePath "$RESULT_BUNDLE_PATH"
    )
    if [ -z "${GITHUB_ACTIONS:-}" ]; then
        spm_cache="${HACKERS_SPM_CACHE:-$HOME/Library/Caches/Hackers/SourcePackages}"
        xcodebuild_args+=(-clonedSourcePackagesDirPath "$spm_cache")
    fi
    if [ ${#MODULES_TO_RUN[@]} -lt ${#ALL_MODULES[@]} ]; then
        for filter in "${TARGET_FILTERS[@]}"; do
            xcodebuild_args+=("-only-testing:$filter")
        done
    fi

    if ! run_xcodebuild_suite "$LABEL" "$BASE_DIR/Packages" "$RESULT_BUNDLE_PATH" "${TARGET_FILTERS[@]}" -- "${xcodebuild_args[@]}"; then
        OVERALL_STATUS=1
    fi
fi

if [ "$RUN_APP_TESTS" = true ]; then
    APP_BUNDLE_PATH="$(validate_bundle_path "${APP_TEST_RESULT_BUNDLE_PATH:-$BASE_DIR/artifacts/xcresults/Hackers-AppTests.xcresult}" "APP_TEST_RESULT_BUNDLE_PATH")"
    if [ -n "${CI_APP_TEST_PLAN:-}" ]; then
        app_xcodebuild_args=(
            test-without-building
            -xctestrun "$CI_APP_TEST_PLAN"
            -destination "$RESOLVED_DESTINATION"
            -resultBundlePath "$APP_BUNDLE_PATH"
            -only-testing:HackersAppTests
        )
    else
        app_xcodebuild_args=(
            test
            -project "$BASE_DIR/Hackers.xcodeproj"
            -scheme Hackers
            -destination "$RESOLVED_DESTINATION"
            -onlyUsePackageVersionsFromResolvedFile
            -resultBundlePath "$APP_BUNDLE_PATH"
            -only-testing:HackersAppTests
        )
        if [ -z "${GITHUB_ACTIONS:-}" ]; then
            spm_cache="${HACKERS_SPM_CACHE:-$HOME/Library/Caches/Hackers/SourcePackages}"
            app_xcodebuild_args+=(-clonedSourcePackagesDirPath "$spm_cache")
        fi
    fi

    if ! run_xcodebuild_suite "HackersAppTests" "$BASE_DIR" "$APP_BUNDLE_PATH" "HackersAppTests" -- "${app_xcodebuild_args[@]}"; then
        OVERALL_STATUS=1
    fi
fi

exit "$OVERALL_STATUS"
