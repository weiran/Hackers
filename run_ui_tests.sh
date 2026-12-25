#!/bin/bash
set -euo pipefail

resolve_default_destination() {
  if [[ -n "${DESTINATION:-}" ]]; then
    printf '%s' "$DESTINATION"
    return
  fi
  if [[ -n "${CI_DEVICE_UDID:-}" ]]; then
    printf 'platform=iOS Simulator,id=%s' "$CI_DEVICE_UDID"
    return
  fi
  if [[ -n "${CI_DESTINATION:-}" ]]; then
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

TEST_DESTINATION="$(resolve_default_destination)"
MODE="${1:-smoke}"

SMOKE_TESTS=(
  FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
  FeedAndSettingsUITests/testSafariReaderSettingAndPresentation
  BrowserCommentsUITests/testBrowserSheetGesturesAndChrome
  NavigationAndCommentsUITests/testPageHistoryEdgeSwipesInBrowser
  NavigationAndCommentsUITests/testSwipeToCollapseThread
  CommentingUITests/testComposerReplyDraftAndPosting
)

SHARD1_TESTS=(
  FeedAndSettingsUITests/testPublicProfiles
  FeedAndSettingsUITests/testRepliesInbox
  FeedAndSettingsUITests/testProfileVotesAndBookmarks
  FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
  FeedAndSettingsUITests/testWidgetRoutingAndInAppBrowserDismissal
  FeedAndSettingsUITests/testSafariReaderSettingAndPresentation
  FeedAndSettingsUITests/testSearchByKeywordAndAuthor
  FeedAndSettingsUITests/testFeedsAndTapToOpen
  FeedAndSettingsUITests/testLoginFailureAndSuccessUseMockedAuthentication
  BrowserCommentsUITests/testBrowserControlsAdaptToVerticalBar
  BrowserCommentsUITests/testArticleCommentsToggleIsOnlyOnDuo
  BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
  BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
  BrowserCommentsUITests/testBrowserSheetGesturesAndChrome
  BrowserCommentsUITests/testBrowserScrollPreservationAndReturnToTop
)

SHARD2_TESTS=(
  CommentVotingUITests/testUpvotingCommentShowsUpvotedStateAfterVotingCompletes
  NavigationAndCommentsUITests/testSystemBackSwipes
  NavigationAndCommentsUITests/testPageHistoryEdgeSwipesInBrowser
  NavigationAndCommentsUITests/testPageHistorySwipesStartAtScreenEdgeInLandscape
  NavigationAndCommentsUITests/testArticleNavigationAndScrollRestoration
  NavigationAndCommentsUITests/testCommentsReadingNavigationAndLinks
  NavigationAndCommentsUITests/testRememberCollapsedThreadsAcrossLaunches
  NavigationAndCommentsUITests/testSwipeToCollapseThread
  NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
  NavigationAndCommentsUITests/testCommentsRecoverFromInterruptedPageWithoutInteraction
  CommentingUITests/testComposerReplyDraftAndPosting
  CommentingUITests/testDelayedPostingLocksControlsThenDismissesKeyboard
  CommentingUITests/testOutcomeUnknownAlertCheckAgainResolvesOnce
)

FULL_TESTS=(
  "${SHARD1_TESTS[@]}"
  "${SHARD2_TESTS[@]}"
)

FUNCTIONAL_TEST_SOURCES=(
  HackersUITests/HackersUITests.swift
  HackersUITests/BrowserCommentsUITests.swift
  HackersUITests/CommentVotingUITests.swift
  HackersUITests/NavigationAndCommentsUITests.swift
  HackersUITests/CommentingUITests.swift
)

case "$MODE" in
  smoke)
    SELECTED_TESTS=("${SMOKE_TESTS[@]}")
    ;;
  shard1)
    SELECTED_TESTS=("${SHARD1_TESTS[@]}")
    ;;
  shard2)
    SELECTED_TESTS=("${SHARD2_TESTS[@]}")
    ;;
  single)
    if [[ $# -ne 2 ]]; then
      echo "Usage: $0 single ClassName/testMethod" >&2
      exit 2
    fi
    SELECTED_TESTS=("$2")
    ;;
  full|--full)
    MODE=full
    SELECTED_TESTS=("${FULL_TESTS[@]}")
    ;;
  *)
    echo "Unknown UI test mode: $MODE (expected smoke, full, shard1, shard2, or single)" >&2
    exit 2
    ;;
esac

/usr/bin/python3 - "${FUNCTIONAL_TEST_SOURCES[@]}" -- "${FULL_TESTS[@]}" -- "${SELECTED_TESTS[@]}" <<'PY'
import re
import sys

separator = sys.argv.index("--")
source_paths = sys.argv[1:separator]
end = sys.argv.index("--", separator + 1)
manifest = sys.argv[separator + 1:end]
selected = sys.argv[end + 1:]
if not selected or len(selected) != len(set(selected)) or not set(selected).issubset(manifest):
    raise SystemExit(f"Invalid or duplicate functional UI test selection: {selected!r}")
discovered = []

for source_path in source_paths:
    source = open(source_path, encoding="utf-8").read()
    classes = re.findall(
        r"^final class ([A-Za-z0-9_]+): HackersUITestCase \{",
        source,
        re.MULTILINE,
    )
    if len(classes) != 1:
        raise SystemExit(f"Expected one functional UI test class in {source_path}, found {classes!r}")
    discovered.extend(
        f"{classes[0]}/{test_name}"
        for test_name in re.findall(r"^    func (test[A-Za-z0-9_]+)\(", source, re.MULTILINE)
    )

if len(manifest) != len(set(manifest)):
    raise SystemExit("Full UI test manifest contains duplicate test names")
if manifest != discovered:
    missing = [name for name in discovered if name not in manifest]
    stale = [name for name in manifest if name not in discovered]
    raise SystemExit(
        "Full UI test manifest does not match the functional UI test sources. "
        f"Missing: {missing!r}; stale: {stale!r}; "
        f"expected source order: {discovered!r}"
    )
PY

TEST_SELECTION=()
EXPECTED_IDENTIFIERS=()
for test_identifier in "${SELECTED_TESTS[@]}"; do
  TEST_SELECTION+=("-only-testing:HackersUITests/$test_identifier")
  EXPECTED_IDENTIFIERS+=("$test_identifier()")
done

if [[ "$MODE" == "single" ]]; then
  RESULT_BUNDLE_PATH="${RESULT_BUNDLE_PATH:-artifacts/xcresults/${2//\//-}.xcresult}"
else
  RESULT_BUNDLE_PATH="${RESULT_BUNDLE_PATH:-artifacts/xcresults/Hackers-UITests-${MODE}.xcresult}"
fi
rm -rf "$RESULT_BUNDLE_PATH"
mkdir -p "$(dirname "$RESULT_BUNDLE_PATH")"

XCTESTRUN_PATH="${CI_TEST_PLAN:-${CI_UI_TEST_PLAN:-}}"
if [[ -n "$XCTESTRUN_PATH" ]]; then
  COMMAND=(xcodebuild test-without-building -xctestrun "$XCTESTRUN_PATH")
else
  COMMAND=(xcodebuild test -project Hackers.xcodeproj -scheme Hackers)
  if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
    SPM_CACHE="${HACKERS_SPM_CACHE:-$HOME/Library/Caches/Hackers/SourcePackages}"
    COMMAND+=(-clonedSourcePackagesDirPath "$SPM_CACHE")
  fi
fi
COMMAND+=(
  -destination "$TEST_DESTINATION"
  -parallel-testing-enabled NO
  -test-timeouts-enabled YES
  -default-test-execution-time-allowance 300
  -maximum-test-execution-time-allowance 300
  -resultBundlePath "$RESULT_BUNDLE_PATH"
)

if [[ "${UI_TEST_RETRY:-0}" == "1" ]]; then
  COMMAND+=(-retry-tests-on-failure -test-iterations 2)
fi

COMMAND+=("${TEST_SELECTION[@]}")

{
  xcodebuild -version
  echo "Mode: $MODE. Destination: $TEST_DESTINATION. Retry: ${UI_TEST_RETRY:-0}."
  git rev-parse HEAD
  printf '%q ' "${COMMAND[@]}"
  printf '\n'
} | tee "${RESULT_BUNDLE_PATH%.xcresult}.txt"

"${COMMAND[@]}"

xcrun xcresulttool get test-results tests \
  --path "$RESULT_BUNDLE_PATH" \
  --compact | /usr/bin/python3 -c '
import json
import sys

mode = sys.argv[1]
expected = sys.argv[2:]
root = json.load(sys.stdin)
cases = []

def visit(node):
    if isinstance(node, dict):
        if node.get("nodeType") == "Test Case":
            cases.append(node)
        for value in node.values():
            visit(value)
    elif isinstance(node, list):
        for value in node:
            visit(value)

visit(root)
identifiers = [test.get("nodeIdentifier", test["name"]) for test in cases]
failures = [test["name"] for test in cases if test.get("result") != "Passed"]
flaky = [
    test.get("nodeIdentifier", test["name"])
    for test in cases
    if test.get("result") == "Passed"
    and any(child.get("result") == "Failed" for child in test.get("children", []))
]
for name in flaky:
    print(f"::warning::Flaky UI test passed on retry: {name}")
if failures:
    raise SystemExit("UI test result bundle contains non-passing cases: {}".format(", ".join(failures)))

if len(identifiers) != len(set(identifiers)):
    raise SystemExit(f"{mode.capitalize()} result contains duplicate test cases: {identifiers!r}")
if sorted(identifiers) != sorted(expected):
    missing = sorted(set(expected) - set(identifiers))
    unexpected = sorted(set(identifiers) - set(expected))
    raise SystemExit(
        f"{mode.capitalize()} result mismatch. Missing: {missing!r}; "
        f"unexpected: {unexpected!r}; got: {identifiers!r}"
    )

if mode == "single":
    print(f"Verified {identifiers[0]} passed exactly once.")
else:
    print(f"Verified {len(identifiers)} {mode} UI test case(s) in the result bundle.")
' "$MODE" "${EXPECTED_IDENTIFIERS[@]}"
