#!/bin/bash
set -euo pipefail

# Share the build, but isolate each test runner and result bundle.
case "${1:-}" in
  single) cases=("${SINGLE_TEST:?Expected ClassName/testMethod}") ;;
  comments)
    cases=(
      CommentingUITests/testComposerReplyDraftAndPosting
      CommentingUITests/testDelayedPostingLocksControlsThenDismissesKeyboard
      CommentingUITests/testOutcomeUnknownAlertCheckAgainResolvesOnce
      CommentingUITests/testFailureShowsInlineErrorAndKeepsDraft
      CommentVotingUITests/testUpvotingCommentShowsUpvotedStateAfterVotingCompletes
    ) ;;
  swipes)
    cases=(
      NavigationAndCommentsUITests/testSwipeToCollapseThread
      NavigationAndCommentsUITests/testSwipingDeepReplyReturnsToOffscreenThreadRoot
      NavigationAndCommentsUITests/testPageHistoryEdgeSwipesInBrowser
      NavigationAndCommentsUITests/testPageHistorySwipesStartAtScreenEdgeInLandscape
    ) ;;
  navigation)
    cases=(
      NavigationAndCommentsUITests/testSystemBackSwipes
      NavigationAndCommentsUITests/testArticleNavigationAndScrollRestoration
      NavigationAndCommentsUITests/testCommentsReadingNavigationAndLinks
      NavigationAndCommentsUITests/testRememberCollapsedThreadsAcrossLaunches
    ) ;;
  browser)
    cases=(
      BrowserCommentsUITests/testBrowserSheetGesturesAndChrome
      BrowserCommentsUITests/testBrowserScrollPreservationAndReturnToTop
      BrowserCommentsUITests/testBrowserLargeThreadBranchCollapseAndReturnToTop
      BrowserCommentsUITests/testBrowserControlsAdaptToVerticalBar
      BrowserCommentsUITests/testCustomBrowserExpandedCommentsBlockMediaAutoplay
      BrowserCommentsUITests/testCustomBrowserCollapsedCommentsRetainMediaAutoplay
    ) ;;
  feed)
    cases=(
      FeedAndSettingsUITests/testSmokeLaunchFeedAndSettings
      FeedAndSettingsUITests/testSafariReaderSettingAndPresentation
      FeedAndSettingsUITests/testLoginFailureAndSuccessUseMockedAuthentication
      FeedAndSettingsUITests/testRepliesInbox
      FeedAndSettingsUITests/testWidgetRoutingAndInAppBrowserDismissal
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
