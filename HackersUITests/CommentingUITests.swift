import Shared
import XCTest

@MainActor
final class CommentingUITests: HackersUITestCase {
    private var composerCollapsed: XCUIElement {
        app.buttons.matching(identifier: AccessibilityIdentifier.Comments.composerCollapsed).firstMatch
    }

    private var composerEditor: XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: AccessibilityIdentifier.Comments.composerEditor)
            .firstMatch
    }

    private var nextCommentButton: XCUIElement {
        app.buttons.matching(identifier: AccessibilityIdentifier.Comments.nextCommentButton).firstMatch
    }

    private func replyButton(commentID: Int) -> XCUIElement {
        app.buttons.matching(identifier: AccessibilityIdentifier.Comments.reply(commentID)).firstMatch
    }

    private func commentRow(_ id: Int) -> XCUIElement {
        app.buttons.matching(identifier: AccessibilityIdentifier.Comments.comment(id)).firstMatch
    }

    private func assertScrolledToComment(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars.firstMatch
        let top = bar.exists ? max(commentsList.frame.minY, bar.frame.maxY) : commentsList.frame.minY
        guard waitForStableFrame(of: row, timeout: 5, condition: { abs($0.minY - top) <= 8 }) != nil else {
            addVisibilityFailureDiagnostics(for: row, in: commentsList)
            return XCTFail("Expected the requested comment just below \(top), got \(row.frame)", file: file, line: line)
        }
        assertHittable(row, file: file, line: line)
    }

    private func openComposer(expectedPreview: String? = nil) -> XCUIElement {
        let preview = composerCollapsed
        let viewport = app.frame
        guard waitForStableFrame(of: preview, timeout: 20, condition: { viewport.contains($0) }) != nil else {
            addVisibilityFailureDiagnostics(for: preview, in: app)
            XCTFail("Expected the collapsed composer to settle on screen")
            return composerEditor
        }
        if let expectedPreview {
            XCTAssertTrue(preview.label.contains(expectedPreview))
        }
        preview.press(forDuration: 0.2)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "The editor should take focus")
        return composerEditor
    }

    @discardableResult
    private func assertPostingControlsAboveKeyboard() -> XCUIElement {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "Expected the software keyboard while editing")
        let editor = assertHittable(composerEditor)
        let post = assertHittable(app.buttons[AccessibilityIdentifier.Comments.composerPost])
        let keyboardTop = keyboard.frame.minY
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboardTop, "The keyboard covers the editor")
        XCTAssertLessThanOrEqual(post.frame.maxY, keyboardTop, "The keyboard covers Post")
        return post
    }

    func testCompactThreadHidesTabs() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        XCUIDevice.shared.orientation = .portrait
        launchApp(configuration: UITestLaunchConfiguration(
            authenticated: true, commentingEnabled: true
        ))
        let feed = assertHittable(app.collectionViews[AccessibilityIdentifier.Feed.list])
        let start = feed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -180)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        attachScreenshot("Scrolled feed")
        assertHittable(feed.buttons["202 comments"]).tap()
        assertHittable(composerCollapsed)
        let initialFrame = try XCTUnwrap(waitForStableFrame(of: composerCollapsed, timeout: 5) {
            app.frame.contains($0)
        })
        XCTAssertLessThanOrEqual(app.frame.maxY - initialFrame.maxY, 34,
                                 "The composer should sit within the bottom safe area")
        let row = assertHittable(commentRow(UITestFixtureReference.firstScreenshotCommentID))
        // The linked first line is part of the combined comment accessibility element.
        tapAbsolutePoint(x: row.frame.minX + 45, y: row.frame.minY + 52)
        assertFixtureArticleLoaded(timeout: 10)
        edgeSwipeBack()
        assertHittable(composerCollapsed)
        commentsList.swipeUp()
        attachScreenshot("Discussion after returning from a comment link")
        XCTAssertEqual(composerCollapsed.frame.maxY, initialFrame.maxY, accuracy: 2,
                       "Returning from a link must not reserve space for the feed tabs")
        edgeSwipeBack()
        assertHittable(feedMenu("Top"))
        attachScreenshot("Back on the scrolled feed")
        // Returning leaves a cached detail in Feed. Switching tabs must not
        // make that offscreen detail hide the destination's navigation.
        feed.swipeDown()
        selectDestination("Bookmarks")
        assertHasVisibleIntersection(app.staticTexts["No bookmarks yet"], in: app)
        attachScreenshot("Bookmarks after reading")
        selectDestination("History")
        let story = app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHittable(story)
        attachScreenshot("History after reading")
        selectDestination("Feed")
        assertHittable(feedMenu("Top"))
        assertHittable(story).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()
        selectDestination("Bookmarks")
        assertHittable(story)
        attachScreenshot("Bookmarks with a saved story")
        tapPost(story)
        assertHittable(composerCollapsed)
        edgeSwipeBack()
        assertHittable(story)
        selectDestination("Feed")
        assertHittable(feedMenu("Top"))
    }

    func testComposerReplyDraftAndPosting() {
        XCUIDevice.shared.orientation = .portrait
        launchApp(configuration: UITestLaunchConfiguration(
            authenticated: true,
            commentingEnabled: true
        ))

        // Open inside the custom browser sheet to verify keyboard clearance there too.
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8))
        assertFullyContained(browserView, in: app)
        assertHasVisibleIntersection(commentsList, in: app)
        assertHittable(nextCommentButton)

        // 1. Reply targeting focuses editor, exposes target above keyboard, and survives collapse/reopen.
        let reply = replyButton(commentID: UITestFixtureReference.firstScreenshotCommentID)
        scroll(commentsList, untilVisible: reply)
        attachScreenshot("Before replying")
        assertHittable(reply).tap()

        let replyLabel = app.staticTexts[AccessibilityIdentifier.Comments.composerReplyLabel]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(replyLabel.label.contains("manakov_dev"))
        assertScrolledToComment(commentRow(UITestFixtureReference.firstScreenshotCommentID))
        attachScreenshot("Reply target above composer")
        composerEditor.typeText("First line\nSecond line")
        XCTAssertTrue(
            (composerEditor.value as? String)?.contains("First line\nSecond line") == true,
            "Return should insert a new line without submitting"
        )
        assertPostingControlsAboveKeyboard()

        // Switching targets with the keyboard already open must scroll without
        // waiting for a keyboard notification or discarding the draft.
        let secondID = UITestFixtureReference.secondReplyTargetCommentID
        assertHittable(replyButton(commentID: secondID)).tap()
        let targetRow = commentRow(secondID)
        assertScrolledToComment(targetRow)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertTrue(replyLabel.label.contains("lexicality"))
        targetRow.tap()
        waitForNonExistence(app.keyboards.firstMatch, timeout: 10)
        XCTAssertTrue(composerCollapsed.label.contains("First line"))
        XCTAssertTrue(replyLabel.label.contains("lexicality"), "Collapsing should keep the reply target")
        attachScreenshot("Collapsed reply draft")

        // 2. Reopen preserves full draft and posting inserts the server-confirmed comment.
        let reopened = openComposer(expectedPreview: "First line")
        XCTAssertTrue((reopened.value as? String)?.contains("First line\nSecond line") == true)
        let post = assertPostingControlsAboveKeyboard()
        attachScreenshot("Reopened multiline draft")
        post.tap()

        XCTAssertTrue(
            composerCollapsed.waitForExistence(timeout: 10),
            "The composer should collapse after a successful post"
        )
        waitForNonExistence(app.keyboards.firstMatch, timeout: 5)
        // Scrolling the test to this row would mask a missing or premature app scroll.
        assertScrolledToComment(commentRow(UITestFixtureReference.submittedCommentID))
        attachScreenshot("Submitted comment in context")

        // Next should advance from the newly inserted row.
        assertHittable(nextCommentButton).tap()
        assertScrolledToComment(commentRow(UITestFixtureReference.firstNestedReplyID))

        // This comment cannot reach the top until the keyboard reduces the visible height.
        let nearEnd = UITestFixtureReference.laterScreenshotCommentID
        commentsList.swipeUp(velocity: .fast)
        scroll(commentsList, untilVisible: replyButton(commentID: nearEnd))
        assertHittable(replyButton(commentID: nearEnd)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        assertScrolledToComment(commentRow(nearEnd))
        attachScreenshot("Reply near the end of the discussion")
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.composerCancel]).tap()
        waitForNonExistence(app.keyboards.firstMatch, timeout: 5)
    }
}
