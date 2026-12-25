import Domain
import Shared
import XCTest

@MainActor
final class BrowserCommentsUITests: HackersUITestCase {
    func testBrowserControlsAdaptToVerticalBar() throws {
        if isIPhoneDuoSimulator {
            XCUIDevice.shared.orientation = .landscapeRight
        }
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        assertFixtureArticleLoaded()
        let leading = assertHittable(
            isIPhoneDuoSimulator
                ? app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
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
        XCUIDevice.shared.orientation = isIPhoneDuoSimulator ? .landscapeRight : .portrait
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

    func testCustomBrowserExpandedCommentsBlockMediaAutoplay() throws {
        launchMediaAutoplayFixture(presentation: .expandedComments)

        assertFullyContained(browserView, in: app)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        assertHasVisibleIntersection(commentsList, in: app)
        assertMediaAutoplayState("blocked")
    }

    func testCustomBrowserCollapsedCommentsRetainMediaAutoplay() throws {
        launchMediaAutoplayFixture(presentation: .collapsedBrowser)

        assertHasVisibleIntersection(browserView, in: app)
        assertMediaAutoplayState("play-resolved")
        assertMediaAutoplayState("started")
    }

    func testBrowserSheetGesturesAndChrome() throws {
        XCUIDevice.shared.orientation = .portrait
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(browserView, in: app)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        assertHittable(app.buttons["Share"])
        let firstComment = assertHittable(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)]
        )

        // 1. Collapse via dragging comment content down, verify collapsed preview & toolbar.
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(
            dx: firstComment.frame.midX / app.frame.width,
            dy: firstComment.frame.midY / app.frame.height
        ))
        dragStart.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82)))
        let header = assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        waitForFrameMinY(of: header, greaterThan: app.frame.midY, timeout: 5)
        assertHasVisibleIntersection(header.staticTexts["366 comments"], in: header)
        assertHasVisibleIntersection(header.staticTexts["675"], in: header)
        let reloadButton = assertHittable(app.buttons["Reload"])
        assertHittable(app.buttons["Open in Safari"])
        reloadButton.tap()
        assertFixtureArticleLoaded(text: "Cloudflare Turnstile requiring fingerprintable WebGL")

        // 2. Expand via dragging the collapsed handle back up.
        let sheetHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        let handleStart = app.coordinate(withNormalizedOffset: CGVector(
            dx: sheetHandle.frame.midX / app.frame.width,
            dy: sheetHandle.frame.midY / app.frame.height
        ))
        handleStart.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
        assertFullyContained(firstComment, in: app)
        assertNotVisible(app.buttons["Reload"], in: app)
        assertNotVisible(app.buttons["Open in Safari"], in: app)

        // 3. Collapse via tapping the scrolled-in title pill, then re-expand by tapping the bar.
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded()
        let collapsedHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: collapsedHandle, greaterThan: app.frame.midY, timeout: 5)
        tapAbsolutePoint(x: collapsedHandle.frame.midX, y: collapsedHandle.frame.maxY + 30)
        waitForFrameMaxY(of: collapsedHandle, lessThan: 120, timeout: 5)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)

        // 4. Collapse via dragging the title pill itself.
        let titleFrame = assertHasVisibleIntersection(expandedCommentsTitle, in: app).frame
        let pillStart = app.coordinate(withNormalizedOffset: CGVector(
            dx: titleFrame.midX / app.frame.width,
            dy: titleFrame.midY / app.frame.height
        ))
        pillStart.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)))
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        waitForFrameMinY(of: assertHasVisibleIntersection(commentsSheetHandle, in: app), greaterThan: app.frame.midY, timeout: 5)
    }

    func testBrowserScrollPreservationAndReturnToTop() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let firstComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)]
        let lowerComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        scrollCustomBrowserComments(untilVisible: lowerComment)
        let frameBeforeCollapse = assertHasVisibleIntersection(lowerComment, in: app).frame

        // Repeated collapse/re-expand preserves the scrolled comment position and title pill.
        for _ in 0 ..< 2 {
            let titlePill = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
            tapAbsolutePoint(x: titlePill.frame.maxX - 12, y: titlePill.frame.midY)

            assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
            let sheetHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
            waitForFrameMinY(of: sheetHandle, greaterThan: app.frame.midY, timeout: 5)
            tapAbsolutePoint(x: sheetHandle.frame.midX, y: sheetHandle.frame.maxY + 30)
            waitForFrameMaxY(of: sheetHandle, lessThan: 120, timeout: 5)
            assertHasVisibleIntersection(expandedCommentsTitle, in: app)

            let restoredComment = assertHasVisibleIntersection(lowerComment, in: app)
            XCTAssertEqual(restoredComment.frame.minY, frameBeforeCollapse.minY, accuracy: 4)
            XCTAssertLessThan(assertHasVisibleIntersection(expandedCommentsTitle, in: app).frame.maxY, 120)
        }

        // Status-bar tap scrolls back to the top comment cleanly.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        assertHasVisibleIntersection(firstComment, in: app, timeout: 12)
        let titlePill = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        tapAbsolutePoint(x: titlePill.frame.maxX - 12, y: titlePill.frame.midY)
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
    }

    func testBrowserLargeThreadBranchCollapseAndReturnToTop() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: largeCommentsPostID, presentation: .expandedComments),
            fixtureProfile: .stress
        ))

        let firstComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLargeCommentID)]
        assertHasVisibleIntersection(firstComment, in: app, timeout: 8)

        // Scroll first comment offscreen and confirm status-bar tap returns to top.
        dragCustomBrowserCommentsUp(count: 4)
        XCTAssertFalse(hasVisibleIntersection(firstComment, in: app))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        assertHasVisibleIntersection(firstComment, in: app, timeout: 12)

        // Position a large branch inside the viewport and verify collapse/expand keeps the parent anchored.
        var parent = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeCollapsibleRootCommentID)
        ]
        let firstChild = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeCollapsibleChildCommentID)
        ]
        let viewport = assertHasVisibleIntersection(commentsList, in: app).frame.intersection(app.frame)
        let targetTop = (viewport.minY + viewport.height * 0.36) ... (viewport.minY + viewport.height * 0.70)
        let origin = app.coordinate(withNormalizedOffset: .zero)

        func dragVertically(by distance: CGFloat) {
            let x = viewport.midX - app.frame.minX
            let y = viewport.midY - app.frame.minY
            let start = origin.withOffset(CGVector(dx: x, dy: y - distance / 2))
            let end = origin.withOffset(CGVector(dx: x, dy: y + distance / 2))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }

        for _ in 0 ..< 12 {
            guard let frame = waitForStableFrame(of: parent, timeout: 1, condition: { _ in true }) else {
                dragVertically(by: -viewport.height * 0.35)
                continue
            }
            if targetTop.contains(frame.minY) { break }
            let offset = (targetTop.lowerBound + targetTop.upperBound) / 2 - frame.minY
            let limit = viewport.height * 0.35
            dragVertically(by: min(limit, max(-limit, offset)))
        }

        guard let frameBeforeCollapse = waitForStableFrame(of: parent, timeout: 5, condition: {
            targetTop.contains($0.minY)
        }) else {
            return XCTFail("Expected the parent comment to settle inside the comments viewport: \(parent.frame)")
        }

        // The author link in the header opens a profile. Tap the body to collapse.
        tapAbsolutePoint(x: parent.frame.midX, y: parent.frame.minY + 54)
        waitForNonExistence(firstChild, timeout: 3)
        guard let collapsedFrame = waitForStableFrame(of: parent, timeout: 5, condition: {
            $0.height < frameBeforeCollapse.height - 40
        }) else {
            return XCTFail("Expected the parent comment to collapse")
        }
        parent = assertHasVisibleIntersection(parent, in: app)
        XCTAssertEqual(collapsedFrame.minY, frameBeforeCollapse.minY, accuracy: 4)

        parent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let expansionDeadline = Date().addingTimeInterval(0.6)
        var expansionMinYs: [CGFloat] = []
        while Date() < expansionDeadline {
            if parent.exists {
                expansionMinYs.append(parent.frame.minY)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        guard let expandedFrame = waitForStableFrame(of: parent, timeout: 5, condition: {
            $0.height > collapsedFrame.height + 40
        }) else {
            return XCTFail("Expected the parent comment to expand without leaving the viewport")
        }
        XCTAssertEqual(expandedFrame.minY, collapsedFrame.minY, accuracy: 4)
        let maximumExpansionDisplacement = expansionMinYs
            .map { abs($0 - collapsedFrame.minY) }
            .max() ?? 0
        XCTAssertLessThanOrEqual(maximumExpansionDisplacement, 24)
        XCTAssertTrue(firstChild.waitForExistence(timeout: 3))
    }

    private func launchMediaAutoplayFixture(presentation: PostLinkPresentation) {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: presentation),
            mediaPlayback: .autoplayFixture
        ))
    }

    private func assertMediaAutoplayState(_ state: String, timeout: TimeInterval = 45) {
        let article = app.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        XCTAssertTrue(article.waitForExistence(timeout: timeout), app.debugDescription)
        XCTAssertTrue(
            article.staticTexts[state].waitForExistence(timeout: timeout),
            "Expected media autoplay fixture to report \(state).\n\(app.debugDescription)"
        )
    }
}
