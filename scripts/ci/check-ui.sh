#!/bin/bash
set -euo pipefail

# Share the build, but isolate each test runner and result bundle.
case "${1:-}" in
  single) cases=("${SINGLE_TEST:?Expected ClassName/testMethod}") ;;
  comments)
    cases=(
      CommentingUITests/testReplyShowsTargetUsernameAndFocusedEditor
      CommentingUITests/testDraftPersistsAcrossCollapseAndReopen
      CommentingUITests/testPostingFlowWithSuccessFixture
      CommentingUITests/testCustomBrowserComposerRemainsAboveKeyboard
      CommentingUITests/testDelayedPostingLocksControlsThenDismissesKeyboard
    ) ;;
  navigation)
    cases=(
      NavigationAndCommentsUITests/testSwipingCommentRowCollapsesThread
      NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
      NavigationAndCommentsUITests/testSwipingNearEndAlignsCollapsedThread
      NavigationAndCommentsUITests/testArticleBackRestoresScrolledComments
      NavigationAndCommentsUITests/testFeedArticleBackReturnsToTopAfterViewingAnotherThread
    ) ;;
  browser)
    cases=(
      BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
      BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
      BrowserCommentsUITests/testCustomBrowserCommentsSheetCollapsedPreview
      BrowserCommentsUITests/testCustomBrowserTitlePillTapCollapsesExpandedComments
      BrowserCommentsUITests/testCustomBrowserExpandedCommentPreservesScrollPosition
      BrowserCommentsUITests/testBrowserControlsAdaptToVerticalBar
    ) ;;
  feed)
    cases=(
      FeedAndSettingsUITests/testReaderOptionFollowsBrowserModeWithoutResettingPreference
      FeedAndSettingsUITests/testReaderArticlesUseSafariAndReturnToTheirOrigin
      FeedAndSettingsUITests/testLoginFailureAndSuccessUseMockedAuthentication
      FeedAndSettingsUITests/testSmokeOpenCustomBrowserFromFeed
      NavigationAndCommentsUITests/testLaunchesDirectCollapsedStoryRoute
    ) ;;
  *) echo "Choose comments, navigation, browser, feed or single" >&2; exit 2 ;;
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
