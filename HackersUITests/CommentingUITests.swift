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

    private func submittedCommentRow() -> XCUIElement {
        app.buttons
            .matching(identifier: AccessibilityIdentifier.Comments.comment(UITestFixtureReference.submittedCommentID))
            .firstMatch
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
        assertHittable(reply).tap()

        let replyLabel = app.staticTexts[AccessibilityIdentifier.Comments.composerReplyLabel]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(replyLabel.label.contains("manakov_dev"))
        composerEditor.typeText("First line\nSecond line")
        XCTAssertTrue(
            (composerEditor.value as? String)?.contains("First line\nSecond line") == true,
            "Return should insert a new line without submitting"
        )
        assertPostingControlsAboveKeyboard()

        let targetRow = app.buttons
            .matching(identifier: AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID))
            .firstMatch
        assertHittable(targetRow).tap()
        waitForNonExistence(app.keyboards.firstMatch, timeout: 10)
        XCTAssertTrue(composerCollapsed.label.contains("First line"))
        XCTAssertTrue(replyLabel.label.contains("manakov_dev"), "Collapsing should keep the reply target")

        // 2. Reopen preserves full draft and posting inserts the server-confirmed comment.
        let reopened = openComposer(expectedPreview: "First line")
        XCTAssertTrue((reopened.value as? String)?.contains("First line\nSecond line") == true)
        assertPostingControlsAboveKeyboard().tap()

        XCTAssertTrue(
            composerCollapsed.waitForExistence(timeout: 10),
            "The composer should collapse after a successful post"
        )
        waitForNonExistence(app.keyboards.firstMatch, timeout: 5)
        let submittedRow = submittedCommentRow()
        scroll(commentsList, untilVisible: submittedRow, maxDrags: 30)
        XCTAssertTrue(
            submittedRow.waitForExistence(timeout: 10),
            "The server-confirmed comment should be inserted into the tree"
        )
    }
}
