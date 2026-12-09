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
        // In the vertical bar the browser is ordinary navigation, so the system Back
        // button leads the bar (Apple's vertical bar guidance); elsewhere the floating
        // browser controls keep their own Close button.
        let leading = assertHittable(
            isIPhoneDuoSimulator ? app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
                : app.buttons["Close"]
        )
        if isIPhoneDuoSimulator {
            // The vertical bar keeps the pinned comments toggle and high-priority Share;
            // secondary page actions live in the overflow menu.
            let toggle = assertHittable(app.buttons["Show Comments"])
            let share = assertHittable(app.buttons["Share"])
            XCTAssertGreaterThan(leading.frame.midX, app.frame.width * 0.8)
            for control in [toggle, share] {
                XCTAssertEqual(control.frame.midX, leading.frame.midX, accuracy: 2)
                XCTAssertGreaterThan(control.frame.minY, leading.frame.minY)
            }
        } else {
            let reload = assertHittable(app.buttons["Reload"])
            assertHittable(app.buttons["Share"])
            assertHittable(app.buttons["Open in Safari"])
            let handle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
            XCTAssertGreaterThan(leading.frame.minY, app.frame.midY)
            XCTAssertLessThanOrEqual(leading.frame.maxY, handle.frame.minY + 1)
            XCTAssertLessThan(leading.frame.midX, app.frame.width * 0.2)
            XCTAssertEqual(leading.frame.midY, reload.frame.midY, accuracy: 2)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Collapsed browser controls"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        assertHittable(collapsedCommentsHeader).tap()
        assertHasVisibleIntersection(commentsList, in: app)
        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Expanded browser comments"
        expanded.lifetime = .keepAlways
        add(expanded)
    }

    func testArticleCommentsToggleIsOnlyOnDuo() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Requires an iPhone") }
        XCUIDevice.shared.orientation = isIPhoneDuoSimulator ? .landscapeRight : .portrait
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .expandedComments)
        ))
        assertHasVisibleIntersection(commentsList, in: app, timeout: 8)

        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Expanded comments toolbar"
        expanded.lifetime = .keepAlways
        add(expanded)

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

        let result = XCTAttachment(screenshot: app.screenshot())
        result.name = "After switching presentation"
        result.lifetime = .keepAlways
        add(result)
    }

    func testStandardIPhoneKeepsBrowserControlsAboveCommentsPanel() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone, !isIPhoneDuoSimulator else {
            throw XCTSkip("Requires a standard iPhone")
        }
        XCUIDevice.shared.orientation = .portrait
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))
        assertFixtureArticleLoaded()
        let share = assertHittable(app.buttons["Share"])
        let handle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        let close = assertHittable(app.buttons["Close"])
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Standard iPhone article and floating browser controls"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        XCTAssertGreaterThan(share.frame.minY, app.frame.midY)
        XCTAssertLessThanOrEqual(share.frame.maxY, handle.frame.minY)
        XCTAssertEqual(share.frame.midY, close.frame.midY, accuracy: 2)
        assertAbsent(app.buttons["Show Comments"].firstMatch)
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

    func testCustomBrowserCommentsSheetCollapsedPreview() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let browser = assertFullyContained(browserView, in: app)
        assertFixtureArticleLoaded()

        collapseCommentsByTappingTitle()
        assertHasVisibleIntersection(
            app.staticTexts["A focused read with the story, context, and conversation kept in one place."],
            in: browser
        )
        assertHasVisibleIntersection(app.staticTexts["366 comments"].firstMatch, in: collapsedCommentsHeader)
        assertHasVisibleIntersection(app.staticTexts["675"].firstMatch, in: collapsedCommentsHeader)
    }

    private func launchMediaAutoplayFixture(presentation: PostLinkPresentation) {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: presentation),
            mediaPlayback: .autoplayFixture
        ))
    }

    private func assertMediaAutoplayState(_ state: String, timeout: TimeInterval = 12) {
        let article = app.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        XCTAssertTrue(article.waitForExistence(timeout: timeout), app.debugDescription)
        XCTAssertTrue(
            article.staticTexts[state].waitForExistence(timeout: timeout),
            "Expected media autoplay fixture to report \(state).\n\(app.debugDescription)"
        )
    }

    func testCustomBrowserExpandedCommentsChrome() throws {
        XCUIDevice.shared.orientation = .portrait
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(browserView, in: app)
        assertHasVisibleIntersection(
            expandedCommentsTitle,
            in: app
        )
        assertHittable(app.buttons["Share"])
        let firstComment = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: app
        )
        XCTAssertEqual(firstComment.frame.minX, 0, accuracy: 1)
        XCTAssertEqual(firstComment.frame.width, app.frame.width, accuracy: 1)

        collapseCommentsByTappingTitle()
        let reloadButton = assertHittable(app.buttons["Reload"])
        assertHittable(app.buttons["Open in Safari"])
        reloadButton.tap()
        assertFixtureArticleLoaded()
        assertHasVisibleIntersection(
            app.staticTexts["A focused read with the story, context, and conversation kept in one place."],
            in: browserView
        )
        let sheetHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: sheetHandle, greaterThan: app.frame.midY, timeout: 5)
        tapAbsolutePoint(x: sheetHandle.frame.midX, y: sheetHandle.frame.maxY + 30)
        waitForFrameMaxY(of: sheetHandle, lessThan: 120, timeout: 5)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        assertNotVisible(app.buttons["Reload"], in: app)
        assertNotVisible(app.buttons["Open in Safari"], in: app)
    }

    func testCustomBrowserTitlePillTapCollapsesExpandedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        _ = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: app
        )
        dragCustomBrowserCommentsUp(count: 1)
        let scrollStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        let scrollEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        scrollStart.press(forDuration: 0.05, thenDragTo: scrollEnd)

        let titlePill = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        let titlePillFrame = titlePill.frame
        assertFullyContained(titlePill, in: app)
        XCTAssertLessThan(titlePillFrame.maxY, 120)
        tapAbsolutePoint(x: titlePillFrame.maxX - 12, y: titlePillFrame.midY)

        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        let sheetHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: sheetHandle, greaterThan: app.frame.midY, timeout: 5)
        let postTapScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        postTapScreenshot.name = "Collapsed comments sheet"
        postTapScreenshot.lifetime = .deleteOnSuccess
        add(postTapScreenshot)
        assertHasVisibleIntersection(
            app.staticTexts["A focused read with the story, context, and conversation kept in one place."],
            in: app
        )
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
    }

    func testCustomBrowserTitlePillDragCollapsesExpandedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let titlePill = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        let titleFrame = titlePill.frame
        let dragStart = app.coordinate(withNormalizedOffset: CGVector(
            dx: titleFrame.midX / app.frame.width,
            dy: titleFrame.midY / app.frame.height
        ))
        let collapsedPosition = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        dragStart.press(forDuration: 0.1, thenDragTo: collapsedPosition)

        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        let collapsedHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: collapsedHandle, greaterThan: app.frame.midY, timeout: 5)
    }

    func testCustomBrowserTopChromeDragCollapsesExpandedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)

        let chromeStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.08))
        let collapsedPosition = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.72))
        chromeStart.press(forDuration: 0.1, thenDragTo: collapsedPosition)

        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        let collapsedHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: collapsedHandle, greaterThan: app.frame.midY, timeout: 5)
    }

    func testCustomBrowserSheetContentDragCollapsesExpandedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let firstComment = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: app
        )
        let start = app.coordinate(withNormalizedOffset: CGVector(
            dx: firstComment.frame.midX / app.frame.width,
            dy: firstComment.frame.midY / app.frame.height
        ))
        let collapsedPosition = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
        start.press(forDuration: 0.1, thenDragTo: collapsedPosition)

        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        let collapsedHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: collapsedHandle, greaterThan: app.frame.midY, timeout: 5)
    }

    func testCustomBrowserCollapsedHandleDragExpandsComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        // Collapse by dragging the content down so the scroll offset stays
        // at the top for the re-expand assertions below.
        let firstCommentForDrag = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: app
        )
        let collapseDragStart = app.coordinate(withNormalizedOffset: CGVector(
            dx: firstCommentForDrag.frame.midX / app.frame.width,
            dy: firstCommentForDrag.frame.midY / app.frame.height
        ))
        collapseDragStart.press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
        )
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)

        let sheetHandle = assertHasVisibleIntersection(commentsSheetHandle, in: app)
        waitForFrameMinY(of: sheetHandle, greaterThan: app.frame.midY, timeout: 5)

        let handle = app.coordinate(withNormalizedOffset: CGVector(
            dx: sheetHandle.frame.midX / app.frame.width,
            dy: sheetHandle.frame.midY / app.frame.height
        ))
        let expandedPosition = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        handle.press(forDuration: 0.1, thenDragTo: expandedPosition)

        assertFullyContained(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)], in: app)
        let expandedTitle = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        XCTAssertLessThan(expandedTitle.frame.maxY, 120)
    }

    func testCustomBrowserPreservesCommentScrollPositionAcrossCollapse() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let lowerComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        scrollCustomBrowserComments(untilVisible: lowerComment)
        let visibleLowerComment = assertHasVisibleIntersection(lowerComment, in: app)
        let frameBeforeCollapse = visibleLowerComment.frame

        for _ in 0 ..< 3 {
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
            let restoredTitle = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
            XCTAssertLessThan(restoredTitle.frame.maxY, 120)
        }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Repeatedly re-expanded comments preserve pill and scroll position"
        screenshot.lifetime = .deleteOnSuccess
        add(screenshot)
    }

    func testCustomBrowserCommentsReturnToTopAfterLongScroll() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let firstComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)]
        assertHasVisibleIntersection(firstComment, in: app)

        let lowerComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        scrollCustomBrowserComments(untilVisible: lowerComment)
        assertHasVisibleIntersection(lowerComment, in: app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()

        assertHasVisibleIntersection(firstComment, in: app, timeout: 12)

        let titlePill = assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        tapAbsolutePoint(x: titlePill.frame.maxX - 12, y: titlePill.frame.midY)
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
    }

    func testCustomBrowserLargeCommentListReturnsToTopAfterLongScroll() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            fixtureProfile: .stress
        ))

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(largeCommentsPostID)], timeout: 8)
        tapPost(post)

        let firstComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLargeCommentID)]
        assertHasVisibleIntersection(firstComment, in: app)

        dragCustomBrowserCommentsUp(count: 4)
        XCTAssertFalse(hasVisibleIntersection(firstComment, in: app))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()

        assertHasVisibleIntersection(firstComment, in: app)

        assertHasVisibleIntersection(app.buttons["UI Test: Large Comments Stress Fixture"], in: app)
    }

    func testCustomBrowserLargeCommentBranchCollapsesAndExpands() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            fixtureProfile: .stress
        ))

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(largeCommentsPostID)], timeout: 8)
        tapPost(post)

        var parent = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeCollapsibleRootCommentID)]
        let firstChild = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeCollapsibleChildCommentID)]
        XCTAssertTrue(firstChild.waitForExistence(timeout: 5))
        scrollCustomBrowserComments(untilVisible: firstChild)
        parent = assertHasVisibleIntersection(parent, in: app)
        assertHasVisibleIntersection(firstChild, in: app)

        tapAbsolutePoint(x: parent.frame.minX + 8, y: parent.frame.minY + 8)

        waitForNonExistence(firstChild, timeout: 2)
        assertHasVisibleIntersection(parent, in: app, timeout: 2)

        parent = assertHasVisibleIntersection(parent, in: app, timeout: 2)
        parent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        XCTAssertTrue(firstChild.waitForExistence(timeout: 2))
        assertHasVisibleIntersection(firstChild, in: app)

        parent = assertHasVisibleIntersection(parent, in: app, timeout: 2)
        parent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()

        waitForNonExistence(firstChild, timeout: 2)
        assertHasVisibleIntersection(parent, in: app, timeout: 2)

        parent = assertHasVisibleIntersection(parent, in: app, timeout: 2)
        parent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(firstChild.waitForExistence(timeout: 2))
        assertHasVisibleIntersection(parent, in: app, timeout: 2)

        parent = assertHasVisibleIntersection(parent, in: app, timeout: 2)
        tapAbsolutePoint(x: parent.frame.maxX - 8, y: parent.frame.minY + 8)

        waitForNonExistence(firstChild, timeout: 2)
        assertHasVisibleIntersection(parent, in: app, timeout: 2)
    }

    func testCustomBrowserExpandedCommentPreservesScrollPosition() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: largeCommentsPostID, presentation: .expandedComments),
            fixtureProfile: .stress
        ))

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

        // Put the parent safely inside the viewport, regardless of screen height
        // or how many lines the fixture takes at this width.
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
        tapAbsolutePoint(x: parent.frame.minX + 8, y: parent.frame.minY + 8)

        waitForNonExistence(firstChild, timeout: 2)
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
        XCTAssertLessThanOrEqual(
            maximumExpansionDisplacement,
            4,
            "Expansion moved the comment viewport: \(expansionMinYs)"
        )
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Expanded comment preserves scroll position"
        screenshot.lifetime = .deleteOnSuccess
        add(screenshot)
    }
}
