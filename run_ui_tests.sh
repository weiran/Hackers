#!/bin/bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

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
    detected="$(xcrun simctl list devices available -j 2>/dev/null | python3 -c '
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
  BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
  BrowserCommentsUITests/testBrowserSheetGesturesAndChrome
  NavigationAndCommentsUITests/testPageHistoryEdgeSwipesInBrowser
  NavigationAndCommentsUITests/testSwipeToCollapseThread
  CommentingUITests/testComposerReplyDraftAndPosting
)

SHARD1_TESTS=(
  FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
  FeedAndSettingsUITests/testWidgetRoutingAndInAppBrowserDismissal
  FeedAndSettingsUITests/testSafariReaderSettingAndPresentation
  FeedAndSettingsUITests/testSearchByKeywordAndAuthor
  FeedAndSettingsUITests/testAccountMenuProfileAndReplies
  FeedAndSettingsUITests/testFeedsAndTapToOpen
  FeedAndSettingsUITests/testReadPostsModesMigrationAndFullyReadFirstPage
  FeedAndSettingsUITests/testStoryFiltersPhraseDomainAndUndo
  FeedAndSettingsUITests/testBrowsingHistoryOrderPersistenceAndClear
  FeedAndSettingsUITests/testBestRangesAndPagination
  FeedAndSettingsUITests/testBestMonthUpvoteResolvesVoteLinks
  BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
  BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
  BrowserCommentsUITests/testBrowserSheetGesturesAndChrome
)

SHARD2_TESTS=(
  BrowserCommentsUITests/testBrowserScrollPreservationAndReturnToTop
  BrowserCommentsUITests/testBrowserLargeThreadBranchCollapseAndReturnToTop
  NavigationAndCommentsUITests/testPageHistoryEdgeSwipesInBrowser
  NavigationAndCommentsUITests/testReaderModeLifecycleAndNavigation
  NavigationAndCommentsUITests/testPageHistorySwipesStartAtScreenEdgeInLandscape
  NavigationAndCommentsUITests/testSwipeToCollapseThread
  NavigationAndCommentsUITests/testNestedCommentAndThreadCollapse
  NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
  CommentingUITests/testCompactThreadHidesTabs
  CommentingUITests/testComposerReplyDraftAndPosting
)

ADAPTIVE_TESTS=(
  FoldContinuityUITests/testFeedKeepsScrollPositionAcrossSizeClassChanges
  FoldContinuityUITests/testCommentsKeepScrollPositionAndScreenAcrossSizeClassChanges
  FoldContinuityUITests/testLandscapeCommentsToolbarAcrossSizeClassChanges
  FoldContinuityUITests/testBrowserControlsSurviveSizeClassChanges
  FoldContinuityUITests/testBrowserHistorySurvivesSizeClassChanges
  FoldContinuityUITests/testReaderSurvivesSizeClassChanges
  FoldContinuityUITests/testBrowserFormStateSurvivesSizeClassChanges
  FoldContinuityUITests/testCommentDraftSurvivesSizeClassChanges
  FoldContinuityUITests/testIPadKeepsCommentsAcrossBackgroundAndRotation
  FoldContinuityUITests/testSafariDismissesToCommentsAfterUnfolding
  FoldContinuityUITests/testWideInAppArticleKeepsFeedVisible
  FoldContinuityUITests/testWideSafariArticleSurvivesFolding
  FoldContinuityUITests/testWidgetLinksReplaceSafariArticle
  FoldContinuityUITests/testWideStoryUsesDetailBrowserAndNativeSidebar
  FoldContinuityUITests/testWideCommentsUseDetailWithoutCustomSheet
  FoldContinuityUITests/testWideBrowserSwitchesToCommentsAndPreservesPage
  FoldContinuityUITests/testWideSearchAndReturnToArticle
  FoldContinuityUITests/testIPadSidebarAndCompactNavigation
  FoldContinuityUITests/testHistorySelectionSurvivesFoldingAStory
  FoldContinuityUITests/testSearchStoryKeepsPositionAcrossFolds
  FoldContinuityUITests/testBrowserControlsAdaptToVerticalBar
  FoldContinuityUITests/testArticleCommentsToggleIsOnlyOnDuo
)

FULL_TESTS=(
  "${SHARD1_TESTS[@]}"
  "${SHARD2_TESTS[@]}"
)

FUNCTIONAL_TEST_SOURCES=(
  HackersUITests/HackersUITests.swift
  HackersUITests/BrowserCommentsUITests.swift
  HackersUITests/NavigationAndCommentsUITests.swift
  HackersUITests/CommentingUITests.swift
)

ADAPTIVE_TEST_SOURCES=(
  HackersUITests/FoldContinuityUITests.swift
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
  adaptive)
    SELECTED_TESTS=("${ADAPTIVE_TESTS[@]}")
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
  validate|--validate-only)
    MODE=validate
    SELECTED_TESTS=("${FULL_TESTS[@]}")
    ;;
  *)
    echo "Unknown UI test mode: $MODE (expected smoke, full, shard1, shard2, adaptive, single, or validate)" >&2
    exit 2
    ;;
esac

python3 - "${FUNCTIONAL_TEST_SOURCES[@]}" -- "${FULL_TESTS[@]}" -- "${ADAPTIVE_TEST_SOURCES[@]}" -- "${ADAPTIVE_TESTS[@]}" -- "${SELECTED_TESTS[@]}" <<'PY'
import re
import sys

args = sys.argv[1:]
sep1 = args.index("--")
sep2 = args.index("--", sep1 + 1)
sep3 = args.index("--", sep2 + 1)
sep4 = args.index("--", sep3 + 1)
functional_sources = args[:sep1]
functional_manifest = args[sep1 + 1:sep2]
adaptive_sources = args[sep2 + 1:sep3]
adaptive_manifest = args[sep3 + 1:sep4]
selected = args[sep4 + 1:]

def discover(paths):
    found = []
    for source_path in paths:
        source = open(source_path, encoding="utf-8").read()
        classes = re.findall(
            r"^final class ([A-Za-z0-9_]+): HackersUITestCase \{",
            source,
            re.MULTILINE,
        )
        if len(classes) != 1:
            raise SystemExit(f"Expected one UI test class in {source_path}, found {classes!r}")
        found.extend(
            f"{classes[0]}/{test_name}"
            for test_name in re.findall(r"^    func (test[A-Za-z0-9_]+)\(", source, re.MULTILINE)
        )
    return found

def check_manifest(label, sources, manifest):
    discovered = discover(sources)
    if len(manifest) != len(set(manifest)):
        raise SystemExit(f"{label} UI test manifest contains duplicate test names")
    if manifest != discovered:
        missing = [name for name in discovered if name not in manifest]
        stale = [name for name in manifest if name not in discovered]
        raise SystemExit(
            f"{label} UI test manifest does not match source files. "
            f"Missing: {missing!r}; stale: {stale!r}; "
            f"expected source order: {discovered!r}"
        )

check_manifest("Full", functional_sources, functional_manifest)
check_manifest("Adaptive", adaptive_sources, adaptive_manifest)

all_known = set(functional_manifest) | set(adaptive_manifest)
if not selected or len(selected) != len(set(selected)) or not set(selected).issubset(all_known):
    raise SystemExit(f"Invalid or duplicate UI test selection: {selected!r}")
PY

if [[ "$MODE" == "validate" ]]; then
  echo "Validated ${#FULL_TESTS[@]} functional and ${#ADAPTIVE_TESTS[@]} adaptive UI test manifest entries."
  exit 0
fi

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
if [[ "$RESULT_BUNDLE_PATH" != *.xcresult ]]; then
  echo "RESULT_BUNDLE_PATH must end with .xcresult (got: $RESULT_BUNDLE_PATH)" >&2
  exit 2
fi
if [[ -e "$RESULT_BUNDLE_PATH" ]]; then
  rm -rf "$RESULT_BUNDLE_PATH"
fi
mkdir -p "$(dirname "$RESULT_BUNDLE_PATH")"

XCTESTRUN_PATH="${CI_TEST_PLAN:-${CI_UI_TEST_PLAN:-}}"
if [[ -n "$XCTESTRUN_PATH" ]]; then
  COMMAND=(xcodebuild test-without-building -xctestrun "$XCTESTRUN_PATH")
else
  COMMAND=(xcodebuild test -project Hackers.xcodeproj -scheme Hackers -onlyUsePackageVersionsFromResolvedFile)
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

xcodebuild_status=0
"${COMMAND[@]}" || xcodebuild_status=$?

verify_status=0
if [[ -d "$RESULT_BUNDLE_PATH" ]]; then
  VERIFY_ARGS=("$MODE")
  if [[ "$MODE" == "adaptive" ]]; then
    VERIFY_ARGS=(--allow-skipped "$MODE")
  fi
  xcrun xcresulttool get test-results tests \
    --path "$RESULT_BUNDLE_PATH" \
    --compact | python3 scripts/ci/verify-ui-xcresult.py "${VERIFY_ARGS[@]}" "${EXPECTED_IDENTIFIERS[@]}" || verify_status=$?
else
  echo "UI test result bundle was not created at $RESULT_BUNDLE_PATH" >&2
  verify_status=1
fi

if [[ "$xcodebuild_status" -ne 0 ]]; then
  exit "$xcodebuild_status"
fi
exit "$verify_status"
