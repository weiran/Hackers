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

BASE_DIR="$(pwd)"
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
        *)
            if target_for_module "$1" >/dev/null; then
                MODULES_TO_RUN+=("$1")
            else
                print_status $RED "Error: Unknown module '$1'"
                print_status $YELLOW "Available modules: Domain, Networking, Data, Shared, DesignSystem, Authentication, Feed, Comments, Settings"
                exit 1
            fi
            shift
            ;;
    esac
done

TARGET_FILTERS=()
if [ ${#MODULES_TO_RUN[@]} -eq 0 ]; then
    LABEL="UnitTests"
    for entry in "${ALL_MODULES[@]}"; do
        IFS=':' read -r name target <<< "$entry"
        MODULES_TO_RUN+=("$name")
        TARGET_FILTERS+=("$target")
    done
else
    if [ ${#MODULES_TO_RUN[@]} -eq 1 ]; then
        LABEL="${MODULES_TO_RUN[0]}"
    else
        LABEL="${MODULES_TO_RUN[*]}"
    fi
    for module_name in "${MODULES_TO_RUN[@]}"; do
        TARGET_FILTERS+=("$(target_for_module "$module_name")")
    done
fi

# Clear global cookie storage to avoid cross-test bleedthrough in Networking tests
xcrun swift -e 'import Foundation; HTTPCookieStorage.shared.cookies?.forEach{ HTTPCookieStorage.shared.deleteCookie($0) }' >/dev/null 2>&1 || true

echo
print_status $CYAN "🚀 Hackers iOS Test Runner"
print_status $BLUE "📱 Destination: ${RESOLVED_DESTINATION}"
print_status $BLUE "📊 Mode: $([ "$VERBOSE" = true ] && echo "Verbose" || echo "Quiet")"
print_status $BLUE "📦 Modules: ${MODULES_TO_RUN[*]}"
echo

temp_output=$(mktemp)
start_time=$(date +%s)

xcodebuild_args=(
    test
    -scheme HackersPackages-Package
    -destination "$RESOLVED_DESTINATION"
    -onlyUsePackageVersionsFromResolvedFile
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

print_status $YELLOW "🧪 Testing ${LABEL}..."

pushd "$BASE_DIR/Packages" >/dev/null
exit_code=0
if [ "$VERBOSE" = true ]; then
    xcodebuild "${xcodebuild_args[@]}" > >(tee "$temp_output") 2>&1 &
    child_pid=$!
else
    xcodebuild "${xcodebuild_args[@]}" > "$temp_output" 2>&1 &
    child_pid=$!
fi

CURRENT_CHILD_PID=$child_pid
if wait "$child_pid"; then
    exit_code=0
else
    exit_code=$?
fi
popd >/dev/null
CURRENT_CHILD_PID=""

end_time=$(date +%s)
duration=$((end_time - start_time))

has_swift_fail=1
has_xctest_fail=1
has_compilation_error=1
has_pass_summary=1
has_process_crash=1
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

if [ "${exit_code:-0}" -ne 0 ]; then
    exit_code=1
fi
if [ $has_swift_fail -eq 0 ] || [ $has_xctest_fail -eq 0 ] || \
   [ $has_compilation_error -eq 0 ] || [ $has_process_crash -eq 0 ] || \
   [ $has_pass_summary -ne 0 ]; then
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
    swift_summaries=$(grep -E "✔ Test run with [1-9][0-9]* tests? .* passed" "$temp_output" || true)
    swift_summary_count=$(printf '%s\n' "$swift_summaries" | grep -c "✔ Test run" || true)
    test_summary=$(grep -E "Executed [1-9][0-9]* tests?, with 0 failures|✔ Test run with [1-9][0-9]* tests? .* passed" "$temp_output" | tail -1 || true)

    if [ "${swift_summary_count:-0}" -gt 1 ]; then
        total_swift_tests=$(printf '%s\n' "$swift_summaries" | awk '{ for (i=1; i<=NF; i++) if ($i=="with") { sum += $(i+1); break } } END { print sum }')
        print_status $GREEN "✅ ${LABEL} - ${total_swift_tests} tests passed across ${swift_summary_count} targets (${duration}s)"
    elif [ -n "$swift_summaries" ]; then
        print_status $GREEN "✅ ${LABEL} - $(printf '%s\n' "$swift_summaries" | tail -1) (${duration}s)"
    elif [ -n "$test_summary" ]; then
        print_status $GREEN "✅ ${LABEL} - $test_summary (${duration}s)"
    else
        print_status $GREEN "✅ ${LABEL} tests passed (${duration}s)"
    fi

    if [ "$VERBOSE" = false ]; then
        extract_individual_tests "$temp_output"
    fi
    rm -f "$temp_output"
    exit 0
else
    print_status $RED "❌ ${LABEL} tests failed (${duration}s)"
    if [ "$VERBOSE" = false ]; then
        extract_individual_tests "$temp_output"
    fi
    parse_test_failures "$temp_output"
    if [ $has_process_crash -eq 0 ]; then
        print_status $RED "   💥 xcodebuild crashed or was terminated unexpectedly"
    fi
    if [ "$VERBOSE" = false ]; then
        print_status $RED "   🔍 Last few lines of output:"
        tail -10 "$temp_output" | sed 's/^/      /'
    fi
    rm -f "$temp_output"
    exit 1
fi
