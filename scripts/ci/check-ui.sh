#!/bin/bash
set -euo pipefail

# Share the build, but isolate each test runner and result bundle.
case "${1:-}" in
  single) cases=("${SINGLE_TEST:?Expected ClassName/testMethod}") ;;
  comments)
    cases=(
      CommentingUITests/testReplyShowsTargetUsernameAndFocusedEditor
      CommentingUITests/testDraftPersistsAcrossCollapseAndReopen
      FeedAndSettingsUITests/testSmokeOpenCustomBrowserFromFeed
    ) ;;
  posting)
    cases=(
      CommentingUITests/testCustomBrowserComposerRemainsAboveKeyboard
      CommentingUITests/testDelayedPostingLocksControlsThenDismissesKeyboard
      CommentingUITests/testPostingFlowWithSuccessFixture
    ) ;;
  swipes)
    cases=(
      NavigationAndCommentsUITests/testSwipingCommentRowCollapsesThread
      NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
      NavigationAndCommentsUITests/testSwipingNearEndAlignsCollapsedThread
    ) ;;
  navigation)
    cases=(
      NavigationAndCommentsUITests/testArticleBackRestoresScrolledComments
      NavigationAndCommentsUITests/testFeedArticleBackReturnsToTopAfterViewingAnotherThread
      NavigationAndCommentsUITests/testLaunchesDirectCollapsedStoryRoute
    ) ;;
  media)
    cases=(
      BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
      BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
      BrowserCommentsUITests/testCustomBrowserExpandedCommentPreservesScrollPosition
    ) ;;
  browser)
    cases=(
      BrowserCommentsUITests/testCustomBrowserCommentsSheetCollapsedPreview
      BrowserCommentsUITests/testCustomBrowserTitlePillTapCollapsesExpandedComments
      BrowserCommentsUITests/testBrowserControlsAdaptToVerticalBar
    ) ;;
  feed)
    cases=(
      FeedAndSettingsUITests/testReaderOptionFollowsBrowserModeWithoutResettingPreference
      FeedAndSettingsUITests/testReaderArticlesUseSafariAndReturnToTheirOrigin
      FeedAndSettingsUITests/testLoginFailureAndSuccessUseMockedAuthentication
    ) ;;
  *) echo "Unknown focused UI group: ${1:-}" >&2; exit 2 ;;
esac

failed=0
for test_id in "${cases[@]}"; do
  echo "::group::$test_id"
  if ./run_ui_tests.sh single "$test_id"; then
    echo "::endgroup::"
    echo "Passed $test_id"
  else
    echo "::endgroup::"
    echo "::error::Failed $test_id"
    failed=1
  fi
done
exit "$failed"
