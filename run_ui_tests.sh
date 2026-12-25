#!/bin/bash
set -euo pipefail

if [[ -n "${DESTINATION:-}" ]]; then
  TEST_DESTINATION="$DESTINATION"
elif [[ -n "${CI_DEVICE_UDID:-}" ]]; then
  TEST_DESTINATION="platform=iOS Simulator,id=$CI_DEVICE_UDID"
elif [[ -n "${CI_DESTINATION:-}" ]]; then
  TEST_DESTINATION="$CI_DESTINATION"
else
  TEST_DESTINATION="platform=iOS Simulator,name=iPhone 17 Pro"
fi
MODE="${1:-smoke}"

SMOKE_TESTS=(
  FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
  FeedAndSettingsUITests/testSmokeOpenCustomBrowserFromFeed
  FeedAndSettingsUITests/testReaderOptionFollowsBrowserModeWithoutResettingPreference
  FeedAndSettingsUITests/testReaderArticlesUseSafariAndReturnToTheirOrigin
  NavigationAndCommentsUITests/testSwipingCommentRowCollapsesThread
  NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
  NavigationAndCommentsUITests/testSwipingNearEndAlignsCollapsedThread
  CommentingUITests/testDraftPersistsAcrossCollapseAndReopen
)

FULL_TESTS=(
  FeedAndSettingsUITests/testPublicProfiles
  FeedAndSettingsUITests/testRepliesInbox
  FeedAndSettingsUITests/testReplyRefreshesCachedThread
  FeedAndSettingsUITests/testProfileVotesAndBookmarks
  FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
  FeedAndSettingsUITests/testWhatsNewFromSettings
  FeedAndSettingsUITests/testSmokeOpenCustomBrowserFromFeed
  FeedAndSettingsUITests/testWidgetOpensInSelectedBrowser
  FeedAndSettingsUITests/testWidgetReplacesOpenInAppBrowser
  FeedAndSettingsUITests/testReaderOptionFollowsBrowserModeWithoutResettingPreference
  FeedAndSettingsUITests/testReaderArticlesUseSafariAndReturnToTheirOrigin
  FeedAndSettingsUITests/testSearchUsesMockedAlgoliaResults
  FeedAndSettingsUITests/testSearchByAuthor
  FeedAndSettingsUITests/testCategoryMenuUsesMockedFeeds
  FeedAndSettingsUITests/testTapToOpen
  FeedAndSettingsUITests/testArticlePreferenceAcrossStoryLists
  FeedAndSettingsUITests/testBookmarkedTextPostThumbnailOpensDiscussion
  FeedAndSettingsUITests/testLoginFailureAndSuccessUseMockedAuthentication
  BrowserCommentsUITests/testBrowserControlsAdaptToVerticalBar
  BrowserCommentsUITests/testArticleCommentsToggleIsOnlyOnDuo
  BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
  BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
  BrowserCommentsUITests/testCustomBrowserCommentsSheetCollapsedPreview
  BrowserCommentsUITests/testCustomBrowserExpandedCommentsChrome
  BrowserCommentsUITests/testCustomBrowserTitlePillTapCollapsesExpandedComments
  BrowserCommentsUITests/testCustomBrowserTitlePillDragCollapsesExpandedComments
  BrowserCommentsUITests/testCustomBrowserTopChromeDragCollapsesExpandedComments
  BrowserCommentsUITests/testCustomBrowserSheetContentDragCollapsesExpandedComments
  BrowserCommentsUITests/testCustomBrowserCollapsedHandleDragExpandsComments
  BrowserCommentsUITests/testCustomBrowserPreservesCommentScrollPositionAcrossCollapse
  BrowserCommentsUITests/testCustomBrowserCommentsReturnToTopAfterLongScroll
  BrowserCommentsUITests/testCustomBrowserLargeCommentListReturnsToTopAfterLongScroll
  BrowserCommentsUITests/testCustomBrowserLargeCommentBranchCollapsesAndExpands
  BrowserCommentsUITests/testCustomBrowserExpandedCommentPreservesScrollPosition
  CommentVotingUITests/testUpvotingCommentShowsUpvotedStateAfterVotingCompletes
  NavigationAndCommentsUITests/testSystemBackSwipeFromCustomBrowserCollapsedComments
  NavigationAndCommentsUITests/testSystemBackSwipeFromCustomBrowserExpandedComments
  NavigationAndCommentsUITests/testPageHistoryTakesEdgeSwipeBeforeStoryBrowserCloses
  NavigationAndCommentsUITests/testPageHistoryTakesEdgeSwipeBeforePushedBrowserCloses
  NavigationAndCommentsUITests/testPageHistorySwipesStartAtScreenEdgeInLandscape
  NavigationAndCommentsUITests/testEdgeSwipeClosesExpandedCommentsDespitePageHistory
  NavigationAndCommentsUITests/testClosingBrowserWithPageHistoryKeepsSystemBackSwipe
  NavigationAndCommentsUITests/testSystemBackSwipeFromComments
  NavigationAndCommentsUITests/testFeedArticleBackReturnsToTopAfterViewingAnotherThread
  NavigationAndCommentsUITests/testArticleBackRestoresScrolledComments
  NavigationAndCommentsUITests/testOpenCommentsFromFeed
  NavigationAndCommentsUITests/testTapCommentAuthorOpensProfileWithoutCollapsingThread
  NavigationAndCommentsUITests/testCommentsRecoverFromInterruptedPageWithoutInteraction
  NavigationAndCommentsUITests/testSuccessfulEmptyThreadShowsNoComments
  NavigationAndCommentsUITests/testLaunchesDirectCommentsRoute
  NavigationAndCommentsUITests/testLaunchesDirectCollapsedStoryRoute
  NavigationAndCommentsUITests/testLaunchesDirectExpandedStoryRoute
  NavigationAndCommentsUITests/testNextCommentButtonStartsAtFirstCommentThenAdvances
  NavigationAndCommentsUITests/testCollapsingCommentKeepsRootContextAvailable
  NavigationAndCommentsUITests/testRememberCollapsedThreadsAcrossLaunches
  NavigationAndCommentsUITests/testSwipingCommentRowCollapsesThread
  NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
  NavigationAndCommentsUITests/testSwipingNearEndAlignsCollapsedThread
  NavigationAndCommentsUITests/testPlainURLInSubmissionOpensLinkedDiscussion
  CommentingUITests/testCommentingHiddenWhenFeatureDisabledAndAuthenticated
  CommentingUITests/testCommentingHiddenWhenEnabledAndLoggedOut
  CommentingUITests/testPostingFlowWithSuccessFixture
  CommentingUITests/testPostingFailureKeepsDraft
  CommentingUITests/testDraftPersistsAcrossCollapseAndReopen
  CommentingUITests/testReplyShowsTargetUsernameAndFocusedEditor
  CommentingUITests/testDirtyReplySwitchPreservesDraftWithoutConfirmation
  CommentingUITests/testDelayedPostingLocksControlsThenDismissesKeyboard
  CommentingUITests/testOutcomeUnknownAlertCheckAgainResolvesOnce
  CommentingUITests/testCustomBrowserComposerRemainsAboveKeyboard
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
    echo "Unknown UI test mode: $MODE (expected smoke, full or single)" >&2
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
  RESULT_BUNDLE_PATH="${RESULT_BUNDLE_PATH:-artifacts/xcresults/Hackers-UITests.xcresult}"
fi
rm -rf "$RESULT_BUNDLE_PATH"
mkdir -p "$(dirname "$RESULT_BUNDLE_PATH")"

if [[ -n "${CI_UI_TEST_PLAN:-}" ]]; then
  COMMAND=(xcodebuild test-without-building -xctestrun "$CI_UI_TEST_PLAN")
else
  COMMAND=(xcodebuild test -project Hackers.xcodeproj -scheme Hackers)
fi
COMMAND+=(
  -destination "$TEST_DESTINATION"
  -parallel-testing-enabled NO
  -test-timeouts-enabled YES
  -default-test-execution-time-allowance 300
  -maximum-test-execution-time-allowance 300
  -resultBundlePath "$RESULT_BUNDLE_PATH"
)

COMMAND+=("${TEST_SELECTION[@]}")

{
  xcodebuild -version
  echo "Mode: $MODE. Functional fixtures with per-test overrides. Safari uses loopback."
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
