import CoreFoundation
import Domain
import Shared
import XCTest

/// Folding or unfolding an iPhone Duo changes the window's horizontal size class. Apple's
/// guidance is that standard containers keep the reader's place through that change, so these
/// tests check the feed and comments stay where they were. XCUITest can't fold the simulator,
/// so the app applies the same horizontal size-class trait change on request
/// (`UITestSizeClassNotification`).
@MainActor
final class FoldContinuityUITests: HackersUITestCase {
    /// Largest acceptable movement of the reference row. The system keeps content in place
    /// relative to the bars, so a change in bar height (up to ~60pt between the vertical rail
    /// and a top bar) can still move it; anything more means the scroll position was lost.
    private let maxShift: CGFloat = 80

    private var backButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
    }

    private func setDuoOrientation(_ orientation: UIDeviceOrientation) {
        guard isIPhoneDuoSimulator else { return }
        let original = XCUIDevice.shared.orientation
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = orientation
    }

    func testFeedKeepsScrollPositionAcrossSizeClassChanges() throws {
        launchApp(linkBrowserMode: .inAppBrowser)
        setHorizontalSizeClass(regular: false)
        let feedList = app.descendants(matching: .any)
            .matching(identifier: AccessibilityIdentifier.Feed.list).firstMatch
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)

        dragUp(feedList, count: 3)
        let reference = try XCTUnwrap(topVisibleElement(prefix: "feed.post.", in: feedList))
        attachScreenshot("Feed before unfold")

        setHorizontalSizeClass(regular: true)
        let regularRow = element(reference.identifier)
        assertHasVisibleIntersection(regularRow, in: app)
        attachScreenshot("Feed unfolded")

        setHorizontalSizeClass(regular: false)
        let restored = try XCTUnwrap(waitForStableFrame(of: element(reference.identifier), timeout: 3) { _ in true })
        attachScreenshot("Feed folded again")
        XCTAssertLessThanOrEqual(
            abs(restored.minY - reference.minY),
            maxShift,
            "Feed row \(reference.identifier) moved from \(reference.minY) to \(restored.minY)"
        )
    }

    func testCommentsKeepScrollPositionAndScreenAcrossSizeClassChanges() throws {
        setDuoOrientation(.portrait)
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: longCommentsPostID)
        ))
        setHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)

        dragUp(commentsList, count: 3)
        if isIPhoneDuoSimulator {
            // Leave the trailing lines of a comment above the first visible
            // author. Restoring that clipped row can push the reader back.
            let first = try XCTUnwrap(topVisibleElement(prefix: "comments.comment.", in: commentsList))
            let viewport = commentsList.frame
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let offset = viewport.minY + 60 - first.minY
            let start = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.midY))
            let end = start.withOffset(CGVector(dx: 0, dy: offset))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        let reference = try XCTUnwrap(topVisibleElement(prefix: "comments.comment.", in: commentsList))
        attachScreenshot("Comments before unfold")
        if isIPhoneDuoSimulator { assertHittable(backButton) }

        for cycle in 1...3 {
            setHorizontalSizeClass(regular: true)
            let unfolded = try XCTUnwrap(
                waitForStableFrame(of: element(reference.identifier), timeout: 3) { _ in true }
            )
            if cycle == 1 { attachScreenshot("Comments unfolded") }
            if isIPhoneDuoSimulator {
                assertHittable(app.buttons["Share"])
                assertHittable(app.buttons[AccessibilityIdentifier.Comments.nextCommentButton])
                XCTAssertFalse(backButton.exists && backButton.isHittable)
            }
            XCTAssertLessThanOrEqual(
                abs(unfolded.minY - reference.minY),
                maxShift,
                "Comment \(reference.identifier) drifted on unfold cycle \(cycle)"
            )

            setHorizontalSizeClass(regular: false)
            assertHasVisibleIntersection(commentsList, in: app)
            let refolded = try XCTUnwrap(
                waitForStableFrame(of: element(reference.identifier), timeout: 3) { _ in true }
            )
            XCTAssertLessThanOrEqual(
                abs(refolded.minY - reference.minY),
                maxShift,
                "Comment \(reference.identifier) accumulated drift by fold cycle \(cycle)"
            )
        }
        attachScreenshot("Comments after three fold cycles")
        if isIPhoneDuoSimulator {
            assertHittable(app.buttons["Share"])
            assertHittable(app.buttons[AccessibilityIdentifier.Comments.nextCommentButton])
            assertHittable(backButton)
        }
    }

    func testLandscapeCommentsToolbarAcrossSizeClassChanges() throws {
        guard isIPhoneDuoSimulator else { throw XCTSkip("Requires an iPhone Duo") }
        setDuoOrientation(.landscapeRight)
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: longCommentsPostID)
        ))
        setHorizontalSizeClass(regular: false)
        assertHittable(backButton)
        let search = app.buttons["Search"].firstMatch
        XCTAssertFalse(search.exists && search.isHittable)
        for cycle in 1...3 {
            setHorizontalSizeClass(regular: true)
            if cycle == 1 { attachScreenshot("Landscape discussion at regular width") }
            assertHittable(app.buttons["Share"])
            assertHittable(app.buttons[AccessibilityIdentifier.Comments.nextCommentButton])
            XCTAssertFalse(backButton.exists && backButton.isHittable)
            XCTAssertTrue(search.exists)

            setHorizontalSizeClass(regular: false)
            assertHittable(app.buttons["Share"])
            assertHittable(app.buttons[AccessibilityIdentifier.Comments.nextCommentButton])
            assertHittable(backButton)
            XCTAssertFalse(search.exists && search.isHittable)
        }
        attachScreenshot("Landscape discussion after three fold cycles")
        backButton.tap()
        assertHittable(feedMenu("Top"))
        assertHittable(search)
        attachScreenshot("Feed controls after returning from discussion")
    }

    func testBrowserControlsSurviveSizeClassChanges() throws {
        guard isIPhoneDuoSimulator else {
            throw XCTSkip("Requires an iPhone Duo")
        }
        // Reproduce the vertical toolbar even when running this test in isolation.
        setDuoOrientation(.landscapeRight)
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .expandedComments)
        ))
        setHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)
        assertHittable(app.buttons["Show Article"])
        attachScreenshot("Browser controls before unfolding")

        for cycle in 1...3 {
            setHorizontalSizeClass(regular: true)
            setHorizontalSizeClass(regular: false)
            if cycle == 1 { attachScreenshot("Browser controls after first fold cycle") }
            assertHittable(app.buttons["Show Article"])
            assertHittable(app.buttons["Share"])
            assertHittable(backButton)
        }
        attachScreenshot("Browser controls after three fold cycles")
        app.buttons["Show Article"].tap()
        assertFixtureArticleLoaded()
        assertHittable(app.buttons["Show Comments"]).tap()
        assertHasVisibleIntersection(commentsList, in: app)
        assertHittable(app.buttons["Show Article"])
    }

    func testBrowserHistorySurvivesSizeClassChanges() throws {
        try launchServedArticle(configuration: .init(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser),
            articleSource: .live
        ))
        let link = app.webViews.links["Open linked page"].firstMatch
        assertHittable(link, timeout: 15).tap()
        let back = app.webViews.links["Return to article"].firstMatch
        assertHittable(back, timeout: 15)
        requestHorizontalSizeClass(regular: true)
        assertAbsent(commentsSheetHandle)
        assertHasVisibleIntersection(back, in: app)
        attachScreenshot("Linked page at regular width")
        requestHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(commentsSheetHandle, in: app)
        assertHittable(back).tap()
        assertHasVisibleIntersection(link, in: app, timeout: 15)
        attachScreenshot("Back to the article at compact width")
    }

    func testReaderSurvivesSizeClassChanges() throws {
        // Leave enough height for Reader to stay in the toolbar instead of More.
        setDuoOrientation(.portrait)
        try launchServedArticle(configuration: .init(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser),
            articleSource: .live
        ))
        assertHittable(app.webViews.links["Open linked page"].firstMatch, timeout: 15)
        assertHittable(app.buttons["Show Reader"].firstMatch, timeout: 15).tap()
        let reader = app.webViews[AccessibilityIdentifier.Browser.reader]
        assertHasVisibleIntersection(reader, in: app, timeout: 10)
        requestHorizontalSizeClass(regular: true)
        assertAbsent(commentsSheetHandle)
        assertHasVisibleIntersection(reader, in: app)
        assertHittable(app.buttons["Hide Reader"].firstMatch)
        attachScreenshot("Reader at regular width")
        requestHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(commentsSheetHandle, in: app)
        assertHasVisibleIntersection(reader, in: app)
        attachScreenshot("Reader back at compact width")
        assertHittable(app.buttons["Hide Reader"].firstMatch).tap()
        assertAbsent(reader)
        assertHittable(app.webViews.links["Open linked page"].firstMatch)
    }

    func testBrowserFormStateSurvivesSizeClassChanges() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        setHorizontalSizeClass(regular: false)
        assertFixtureArticleLoaded()

        let note = assertHittable(app.webViews.textFields["Reader note"])
        note.tap()
        note.typeText("Keep this browser state")
        XCTAssertTrue((note.value as? String)?.hasPrefix("Keep this") == true)
        finishEditingArticle(in: app)

        setHorizontalSizeClass(regular: true)
        setHorizontalSizeClass(regular: false)

        let restored = assertHittable(app.webViews.textFields["Reader note"])
        XCTAssertTrue((restored.value as? String)?.hasPrefix("Keep this") == true)
    }

    func testCommentDraftSurvivesSizeClassChanges() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: screenshotPostID),
            authenticated: true,
            commentingEnabled: true
        ))
        setHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)

        let collapsed = app.buttons
            .matching(identifier: AccessibilityIdentifier.Comments.composerCollapsed).firstMatch
        assertHittable(collapsed).tap()
        let editor = app.descendants(matching: .any)
            .matching(identifier: AccessibilityIdentifier.Comments.composerEditor).firstMatch
        assertHittable(editor).typeText("Draft survives a display transfer")

        let comment = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "comments.comment."))
            .allElementsBoundByIndex.first { $0.isHittable && hasVisibleIntersection($0, in: commentsList) }
        try XCTUnwrap(comment).tap()
        XCTAssertTrue(assertHittable(collapsed).label.contains("Draft survives"))

        for _ in 0..<2 {
            setHorizontalSizeClass(regular: true)
            setHorizontalSizeClass(regular: false)
        }

        XCTAssertTrue(assertHittable(collapsed).label.contains("Draft survives"))
        collapsed.tap()
        XCTAssertTrue((assertHittable(editor).value as? String)?.contains("Draft survives a display transfer") == true)
        attachScreenshot("Reopened draft after folding")
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.composerCancel]).tap()
        waitForNonExistence(app.keyboards.firstMatch, timeout: 5)
        XCTAssertFalse(assertHittable(collapsed).label.contains("Draft survives"))
    }

    func testIPadKeepsCommentsAcrossBackgroundAndRotation() throws {
        guard ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]?.hasPrefix("iPad") == true else {
            throw XCTSkip("Requires an iPad simulator")
        }

        let device = XCUIDevice.shared
        let originalOrientation = device.orientation
        defer { device.orientation = originalOrientation }
        device.orientation = .landscapeLeft
        launchApp(linkBrowserMode: .inAppBrowser)
        let post = app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHittable(post, timeout: 8)
        tapPost(post)
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)
        assertNotVisible(app.buttons["Bookmarks"], in: app)
        assertHittable(app.buttons["Show Sidebar"])
        attachScreenshot("iPad comments before backgrounding")

        // Cover the OS snapshot and resize with a detail selected from the feed.
        // If activate relaunches the process, the feed fixture cannot restore that detail.
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            device.press(.home)
            device.orientation = orientation
            app.activate()
            XCTAssertNotNil(waitForStableFrame(of: app.windows.firstMatch, timeout: 8) {
                orientation.isPortrait ? $0.height > $0.width : $0.width > $0.height
            })
            assertHasVisibleIntersection(commentsList, in: app, timeout: 8)
            assertHittable(post)
            assertNotVisible(app.buttons["Bookmarks"], in: app)
            assertHittable(app.buttons["Show Sidebar"])
        }
        attachScreenshot("iPad comments after backgrounding and rotation")
    }

    func testSafariDismissesToCommentsAfterUnfolding() throws {
        guard #available(iOS 27.3, *), isIPhoneDuoSimulator else {
            throw XCTSkip("Requires an iPhone Duo on iOS 27.3 or later")
        }
        try launchSafariArticle(route: .comments(postID: screenshotPostID))
        setHorizontalSizeClass(regular: false)
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try dismissSafariArticle {
            // Safari obscures the underlying columns until it is dismissed.
            requestHorizontalSizeClass(regular: true)
        }
        assertHasVisibleIntersection(commentsList, in: app)
        let feed = app.descendants(matching: .any).matching(identifier: AccessibilityIdentifier.Feed.list).firstMatch
        assertHasVisibleIntersection(feed, in: app)
        XCTAssertLessThan(feed.frame.width, app.frame.width)
        attachScreenshot("Comments after dismissing Safari on unfold")
        setHorizontalSizeClass(regular: false)
        assertHasVisibleIntersection(title, in: commentsList)
    }

    // Failure modes: Safari covers the feed, a second navigation bar appears above it, Close
    // does nothing or loses the comments underneath, the feed stops responding while an
    // article is open, or a second article is stacked on the first one.
    func testWideInAppArticleKeepsFeedVisible() throws {
        guard #available(iOS 27.3, *) else {
            throw XCTSkip("Safari fills the detail column on iOS 27.3 or later")
        }
        try launchSafariArticle()
        let row = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        guard row.frame.width < app.frame.width * 0.75 else {
            throw XCTSkip("Requires a visible sidebar and detail column")
        }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        try dismissSafariArticle {
            attachScreenshot("In-App Browser beside the feed")
            assertSafariArticle(isBeside: row)
        }
        assertHittable(row)
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try dismissSafariArticle { assertSafariArticle(isBeside: row) }
        assertHasVisibleIntersection(title, in: commentsList)
        assertHittable(row)
        attachScreenshot("Comments after closing the article")
    }

    // Failure modes: the article reloads, goes blank or disappears when the window changes
    // width, or Close stops working afterwards.
    func testWideSafariArticleSurvivesFolding() throws {
        guard #available(iOS 27.3, *) else {
            throw XCTSkip("Safari fills the detail column on iOS 27.3 or later")
        }
        try launchSafariArticle(route: .comments(postID: screenshotPostID))
        guard app.windows.allElementsBoundByIndex.contains(where: { $0.frame.width >= 800 }) else {
            throw XCTSkip("Requires an open landscape Duo or a wide iPad window")
        }
        setHorizontalSizeClass(regular: true)
        let row = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)])
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try dismissSafariArticle {
            let article = app.webViews.staticTexts.matching(
                NSPredicate(format: "label CONTAINS %@", "Swift brings improvements to concurrency")
            ).firstMatch
            for regular in [false, true, false, true] {
                requestHorizontalSizeClass(regular: regular)
                XCTAssertNotNil(waitForStableFrame(of: article, timeout: 8) { $0.width > 0 })
                assertHasVisibleIntersection(article, in: app)
                attachScreenshot("Article at \(regular ? "regular" : "compact") width")
                if regular { assertSafariArticle(isBeside: row) }
            }
            XCTAssertEqual(
                safariArticleSent.wait(timeout: .now() + 2), .timedOut,
                "Changing width must not reload the article"
            )
        }
        assertHasVisibleIntersection(title, in: commentsList)
    }

    // Failure modes: a widget link leaves the open article on top of its story, tapping the
    // same story again shows nothing, or the app ignores touches once Safari has gone.
    func testWidgetLinksReplaceSafariArticle() throws {
        guard #available(iOS 27.3, *) else {
            throw XCTSkip("Safari shows In-App Browser links on iOS 27.3 or later")
        }
        try launchSafariArticle()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        let widget = "com.weiranzhang.Hackers://widget?source=news"
        let article = try XCTUnwrap(URL(string: "\(widget)&id=\(screenshotPostID)&open=article"))
        let discussion = try XCTUnwrap(URL(string: "\(widget)&id=\(longCommentsPostID)&open=discussion"))

        XCUIDevice.shared.system.open(article)
        try dismissSafariArticle {
            XCUIDevice.shared.system.open(article)
            XCTAssertEqual(safariArticleSent.wait(timeout: .now() + 45), .success, "The same story must open again")
            attachScreenshot("Widget article opened twice")
            safariArticleSent.signal()
        }

        XCUIDevice.shared.system.open(article)
        XCTAssertEqual(safariArticleSent.wait(timeout: .now() + 45), .success)
        XCUIDevice.shared.system.open(discussion)
        let comment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)]
        assertHittable(comment, timeout: 20)
        attachScreenshot("Widget discussion after an article")
    }

    private func assertSafariArticle(isBeside row: XCUIElement) {
        let article = app.webViews.firstMatch
        XCTAssertTrue(row.isHittable, "The feed must stay usable while an article is open")
        XCTAssertEqual(article.frame.minX, row.frame.maxX, accuracy: 2, "Safari should fill the detail column")
    }

    func testWideStoryUsesDetailBrowserAndNativeSidebar() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        guard let window = app.windows.allElementsBoundByIndex.first(where: { $0.frame.width >= 800 }) else {
            throw XCTSkip("Requires an open landscape Duo or a wide iPad window")
        }
        assertFixtureArticleLoaded()
        let post = window.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHittable(post)
        XCTAssertFalse(collapsedCommentsHeader.exists)
        XCTAssertFalse(commentsSheetHandle.exists)

        let article = window.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        let expandedWidth = article.frame.width
        let title = article.staticTexts["Swift 6.2 Released"]
        func assertViewportTitleFits() {
            XCTAssertNotNil(waitForStableFrame(of: title, timeout: 5) {
                $0.minX >= article.frame.minX + 8 && $0.maxX <= article.frame.maxX - 8
            }, "A viewport-width heading must remain inside the readable browser column")
        }
        assertViewportTitleFits()
        let note = assertHittable(article.textFields["Reader note"])
        note.tap()
        note.typeText("Keep this page when hiding the feed")
        finishEditingArticle(in: window)
        attachScreenshot("Wide native browser with sidebar")

        if UIDevice.current.userInterfaceIdiom == .pad {
            assertHittable(window.buttons["Show Sidebar"]).tap()
            assertHittable(window.buttons["Bookmarks"])
            assertHittable(window.buttons["Hide Sidebar"]).tap()
            assertNotVisible(window.buttons["Bookmarks"], in: window)
            assertHittable(post)
            XCTAssertTrue((note.value as? String)?.contains("Keep this page") == true)
            assertViewportTitleFits()
            return
        }
        let sidebarButton = window.buttons.matching(NSPredicate(
            format: "identifier CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'sidebar'"
        )).firstMatch
        assertHittable(sidebarButton).tap()
        XCTAssertTrue(waitForStableFrame(of: article, timeout: 5) {
            $0.width > expandedWidth + 100
        } != nil)
        XCTAssertFalse(post.isHittable)
        XCTAssertTrue((note.value as? String)?.contains("Keep this page") == true)
        attachScreenshot("Wide native browser with sidebar hidden")

        assertHittable(sidebarButton).tap()
        let feed = window.descendants(matching: .any)
            .matching(identifier: AccessibilityIdentifier.Feed.list).firstMatch
        assertHasVisibleIntersection(feed, in: window)
        assertHittable(feedMenu("Top"))
        XCTAssertTrue((note.value as? String)?.contains("Keep this page") == true)
        attachScreenshot("Wide native browser sidebar restored")
        assertViewportTitleFits()

        // Repeating the transition catches stale native insets on cached web views.
        assertHittable(sidebarButton).tap()
        XCTAssertNotNil(waitForStableFrame(of: article, timeout: 5) { $0.width > expandedWidth + 100 })
        assertViewportTitleFits()
        assertHittable(sidebarButton).tap()
        XCTAssertNotNil(waitForStableFrame(of: article, timeout: 5) { abs($0.width - expandedWidth) < 2 })
        attachScreenshot("Wide viewport after repeated sidebar transition")
        assertViewportTitleFits()
    }

    func testWideCommentsUseDetailWithoutCustomSheet() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .expandedComments)
        ))
        guard let window = app.windows.allElementsBoundByIndex.first(where: { $0.frame.width >= 800 }) else {
            throw XCTSkip("Requires an open landscape Duo or a wide iPad window")
        }
        assertHittable(window.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)])
        assertHasVisibleIntersection(commentsList, in: app)
        XCTAssertFalse(commentsSheetHandle.exists)
        XCTAssertFalse(collapsedCommentsHeader.exists)
        assertWideToolbarButton("Show Article", in: window)
        XCTAssertFalse(window.buttons["Refresh"].exists)
        let share = assertWideToolbarButton("Share", in: window)
        attachScreenshot("Wide comments in native detail")
        if isIPhoneDuoSimulator {
            let next = assertHittable(window.buttons[AccessibilityIdentifier.Comments.nextCommentButton])
            XCTAssertEqual(next.frame.midX, share.frame.midX, accuracy: 3)
            XCTAssertGreaterThan(next.frame.minY, share.frame.maxY)
            XCTAssertLessThan(next.frame.maxY, assertHittable(window.buttons["Feed"]).frame.minY)
        }
    }

    // Failure modes: missing/inaccessible toggle, wrong post's comments, custom sheet
    // returning in wide layout, lost browser form state, or duplicate toolbar controls.
    func testWideBrowserSwitchesToCommentsAndPreservesPage() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        guard let window = app.windows.allElementsBoundByIndex.first(where: { $0.frame.width >= 800 }) else {
            throw XCTSkip("Requires an open landscape Duo or a wide iPad window")
        }
        assertFixtureArticleLoaded()
        let article = window.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        let note = assertHittable(article.textFields["Reader note"])
        note.tap()
        note.typeText("Preserve this page through comments")
        finishEditingArticle(in: window)
        assertWideToolbarButton("Show Comments", in: window).tap()
        assertHasVisibleIntersection(commentsList, in: window)
        XCTAssertFalse(commentsSheetHandle.exists)
        XCTAssertFalse(collapsedCommentsHeader.exists)
        XCTAssertEqual(window.buttons.matching(NSPredicate(format: "label == 'Show Article'")).count, 1)
        attachScreenshot("Wide toolbar switched to comments")
        assertWideToolbarButton("Show Article", in: window).tap()
        assertFixtureArticleLoaded()
        XCTAssertTrue((assertHittable(article.textFields["Reader note"]).value as? String)?
            .contains("Preserve this page through comments") == true)
        assertWideToolbarButton("Show Comments", in: window)
        attachScreenshot("Wide toolbar restored browser page")
    }

    func testWideSearchAndReturnToArticle() throws {
        launchApp(configuration: .init(
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        guard let window = app.windows.allElementsBoundByIndex.first(where: { $0.frame.width >= 800 }) else {
            throw XCTSkip("Requires an open landscape Duo or a wide iPad window")
        }
        assertFixtureArticleLoaded()
        let note = assertHittable(window.webViews.textFields["Reader note"])
        note.tap()
        note.typeText("Keep the article")
        finishEditingArticle(in: window)
        selectDestination("Search")
        let field = assertHittable(window.searchFields.firstMatch)
        field.tap()
        field.typeText("Migration Guide")
        let result = window.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)]
        assertHasVisibleIntersection(result, in: window, timeout: 8)
        XCTAssertLessThan(result.frame.width, window.frame.width * 0.75)
        attachScreenshot("Wide Search results")
        selectDestination("Feed")
        assertFixtureArticleLoaded()
        XCTAssertTrue((assertHittable(note).value as? String)?.contains("Keep the article") == true)
    }

    func testIPadSidebarAndCompactNavigation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Requires an iPad") }
        launchApp()
        let show = app.buttons["Show Sidebar"]
        let bookmarks = app.buttons["Bookmarks"]
        assertHittable(show)
        assertNotVisible(bookmarks, in: app)
        show.tap()
        assertHittable(bookmarks)
        assertHittable(app.buttons["History"])
        attachScreenshot("iPad sidebar open")
        bookmarks.tap()
        assertNotVisible(bookmarks, in: app)
        assertHasVisibleIntersection(app.staticTexts["No bookmarks yet"], in: app)
        attachScreenshot("iPad Bookmarks after dismissing sidebar")
        requestHorizontalSizeClass(regular: false)
        assertHittable(show)
        selectDestination("Search")
        let field = assertHittable(app.searchFields.firstMatch)
        field.tap()
        field.typeText("Migration")
        let result = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)])
        XCTAssertGreaterThan(result.frame.width, app.windows.firstMatch.frame.width * 0.75)
        assertHittable(show)
        attachScreenshot("Compact iPad Search")
        selectDestination("History")
        assertHasVisibleIntersection(app.staticTexts["No history yet"], in: app)
        openSettings()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        selectDestination("Feed")
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]))
        assertHasVisibleIntersection(commentsList, in: app)
        edgeSwipeBack()
        assertHittable(show)
        requestHorizontalSizeClass(regular: true)
        assertHittable(feedMenu("Top"))
        assertNotVisible(bookmarks, in: app)
    }

    func testHistorySelectionSurvivesFoldingAStory() throws {
        guard isIPhoneDuoSimulator else { throw XCTSkip("Requires an iPhone Duo") }
        setDuoOrientation(.portrait)
        launchApp(configuration: .init(browserMode: .inAppBrowser), historyStorage: UUID())
        setHorizontalSizeClass(regular: false)
        let post = app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)]
        assertHittable(post.buttons["366 comments"], timeout: 8).tap()
        assertHasVisibleIntersection(commentsList, in: app)
        assertHittable(backButton).tap()

        selectDestination("History")
        let history = app.collectionViews[AccessibilityIdentifier.Feed.historyList]
        let historyRow = history.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)]
        tapPost(assertHittable(historyRow, timeout: 8))
        assertHasVisibleIntersection(commentsList, in: app)
        requestHorizontalSizeClass(regular: true)
        assertHasVisibleIntersection(history, in: app)
        setHorizontalSizeClass(regular: false)
        assertHittable(backButton).tap()
        assertHittable(historyRow)
        attachScreenshot("History after folding a discussion and going back")
    }

    func testSearchStoryKeepsPositionAcrossFolds() throws {
        guard isIPhoneDuoSimulator else { throw XCTSkip("Requires an iPhone Duo") }
        launchApp(linkBrowserMode: .inAppBrowser)
        setHorizontalSizeClass(regular: false)
        selectDestination("Search")
        let field = assertHittable(app.searchFields.firstMatch)
        field.tap()
        field.typeText("Cloudflare")
        let result = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)])
        assertHittable(result.buttons["366 comments"]).tap()
        assertHasVisibleIntersection(commentsList, in: app)
        dragUp(commentsList, count: 3)
        let reference = try XCTUnwrap(topVisibleElement(prefix: "comments.comment.", in: commentsList))
        attachScreenshot("Search discussion folded")
        requestHorizontalSizeClass(regular: true)
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)])
        assertHasVisibleIntersection(element(reference.identifier), in: commentsList)
        attachScreenshot("Search discussion unfolded")
        setHorizontalSizeClass(regular: false)
        attachScreenshot("Search discussion refolded")
        let row = try XCTUnwrap(waitForStableFrame(of: element(reference.identifier), timeout: 5) { _ in true })
        XCTAssertLessThanOrEqual(abs(row.minY - reference.minY), maxShift)
        assertHittable(backButton).tap()
        XCTAssertEqual(assertHittable(field).value as? String, "Cloudflare")
        attachScreenshot("Search restored after folding")
    }

    // MARK: - Helpers

    // WebKit's keyboard can cover the selected row on iPad or intercept a tab tap on Duo.
    private func finishEditingArticle(in window: XCUIElement) {
        let dismiss = UIDevice.current.userInterfaceIdiom == .pad
            ? app.buttons["Hide keyboard"].firstMatch
            : app.toolbars.buttons["Done"].firstMatch
        if dismiss.waitForExistence(timeout: 2), dismiss.isHittable {
            dismiss.tap()
        } else {
            // Focusing the field can scroll the heading above the short Duo viewport.
            assertHittable(window.webViews.staticTexts[
                "A focused read with the story, context, and conversation kept in one place."
            ]).tap()
        }
    }

    /// Duo's application frame can describe the inactive outer display. Toolbar buttons
    /// on the inner display must be checked against the actual wide window instead.
    @discardableResult
    private func assertWideToolbarButton(_ title: String, in window: XCUIElement) -> XCUIElement {
        let button = window.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        assertHasVisibleIntersection(button, in: window)
        XCTAssertTrue(button.isHittable)
        return button
    }

    private func requestHorizontalSizeClass(regular: Bool) {
        let name = regular ? UITestSizeClassNotification.regular : UITestSizeClassNotification.compact
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    private func setHorizontalSizeClass(regular: Bool) {
        requestHorizontalSizeClass(regular: regular)
        // Regular width shows the split view's second column; compact width collapses it so
        // the visible column spans the window.
        let feed = app.descendants(matching: .any)
            .matching(identifier: AccessibilityIdentifier.Feed.list).firstMatch
        let layoutChanged = NSPredicate { _, _ in
            let windowWidth = self.app.frame.width
            if regular {
                // The split view shows its sidebar and detail columns together (side by side
                // on a wide display, or the sidebar over the detail on the narrow outer one).
                if self.app.webViews[AccessibilityIdentifier.Browser.fixtureArticle].exists {
                    return !self.commentsSheetHandle.exists
                }
                return feed.exists && feed.frame.width < windowWidth
                    && (self.app.staticTexts["Select a Post"].exists || self.commentsList.exists)
            }
            return [self.commentsList, feed].contains { $0.exists && $0.frame.width > windowWidth * 0.75 }
        }
        let expectation = XCTNSPredicateExpectation(predicate: layoutChanged, object: nil)
        let result = XCTWaiter().wait(for: [expectation], timeout: 5)
        if result != .completed {
            attachScreenshot("Layout switch to \(regular ? "regular" : "compact") failed")
        }
        XCTAssertEqual(
            result,
            .completed,
            "Layout didn't switch to \(regular ? "regular" : "compact") width"
        )
        // Let the size transition and any scroll adjustment finish.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func dragUp(_ container: XCUIElement, count: Int) {
        let start = container.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = container.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        for _ in 0 ..< count {
            start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.1)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
    }

    /// The highest row whose top edge sits inside the container, below its top 15%
    /// so it isn't hidden under the bars.
    private func topVisibleElement(
        prefix: String,
        in container: XCUIElement
    ) -> (identifier: String, minY: CGFloat)? {
        let containerFrame = container.frame
        let threshold = containerFrame.minY + containerFrame.height * 0.15
        let rows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
            .allElementsBoundByIndex
        return rows
            .map { ($0.identifier, $0.frame) }
            .filter { !$0.1.isEmpty && $0.1.minY >= threshold && $0.1.maxY <= containerFrame.maxY }
            .min { $0.1.minY < $1.1.minY }
            .map { ($0.0, $0.1.minY) }
    }

    func testBrowserControlsAdaptToVerticalBar() throws {
        setDuoOrientation(.landscapeRight)
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        assertFixtureArticleLoaded()
        if UIDevice.current.userInterfaceIdiom == .pad {
            // A wide iPad has a native detail toolbar instead of a closable sheet.
            XCTAssertFalse(commentsSheetHandle.exists)
            for title in ["Reload", "Share", "Open in Safari", "Show Comments"] {
                let button = assertHittable(app.buttons[title])
                XCTAssertLessThan(button.frame.midY, app.frame.midY)
            }
            attachScreenshot("iPad detail browser controls")
            app.buttons["Show Comments"].tap()
            assertHasVisibleIntersection(commentsList, in: app)
            assertHittable(app.buttons["Show Article"])
            return
        }
        let leading = assertHittable(
            isIPhoneDuoSimulator
                ? backButton
                : app.buttons["Close"]
        )
        if isIPhoneDuoSimulator {
            let toggle = assertHittable(app.buttons["Show Comments"])
            let share = assertHittable(app.buttons["Share"])
            XCTAssertGreaterThan(leading.frame.midX, app.frame.width * 0.8)
            for control in [toggle, share] {
                XCTAssertEqual(control.frame.midX, leading.frame.midX, accuracy: 2)
                XCTAssertGreaterThan(control.frame.minY, leading.frame.minY)
            }
        } else {
            let handle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
            let controls = [leading, app.buttons["Reload"], app.buttons["Share"], app.buttons["Open in Safari"]]
            for control in controls {
                assertHittable(control)
                XCTAssertGreaterThan(control.frame.minY, app.frame.midY)
                XCTAssertLessThanOrEqual(control.frame.maxY, handle.frame.minY + 1)
            }
        }
        assertHittable(collapsedCommentsHeader).tap()
        assertHasVisibleIntersection(commentsList, in: app)
    }

    func testArticleCommentsToggleIsOnlyOnDuo() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Requires an iPhone") }
        let device = XCUIDevice.shared
        let orientation = device.orientation
        defer { device.orientation = orientation }
        device.orientation = isIPhoneDuoSimulator ? .landscapeRight : .portrait
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .expandedComments)
        ))
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)

        if isIPhoneDuoSimulator {
            assertHittable(app.buttons["Show Article"]).tap()
            assertFixtureArticleLoaded()
            assertHittable(app.buttons["Show Comments"]).tap()
            assertHasVisibleIntersection(commentsList, in: app)
            assertHittable(app.buttons["Show Article"])
        } else {
            assertAbsent(app.buttons["Show Article"].firstMatch)
            collapseCommentsByTappingTitle()
            assertFixtureArticleLoaded()
            assertAbsent(app.buttons["Show Comments"].firstMatch)
        }
    }
}
