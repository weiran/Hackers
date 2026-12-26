import Domain
import Shared
import XCTest

@MainActor
final class NavigationAndCommentsUITests: HackersUITestCase {
    func testPageHistoryEdgeSwipesInBrowser() throws {
        // 1. Story browser: first-page collapsed edge swipe closes to feed; with history,
        // edge swipe navigates page history before closing, and expanded comments still close.
        try launchPageHistory(route: .story(postID: screenshotPostID, presentation: .collapsedBrowser))
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 45)
        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)

        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8))
        assertFullyContained(browserView, in: app)
        collapseCommentsByTappingTitle()
        assertPageHistoryTakesEdgeSwipe(previousPage: "Back")
        openLinkedPage()
        assertHittable(collapsedCommentsHeader).tap()
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        assertHasVisibleIntersection(commentsList, in: app)
        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)

        // 2. Pushed browser from comments: page history takes edge swipe, explicit Back still closes,
        // and the parent comments screen keeps system back-swipe.
        try launchPageHistory(route: .comments(postID: screenshotPostID))
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        tapAbsolutePoint(x: title.frame.midX, y: title.frame.midY)
        assertPageHistoryTakesEdgeSwipe(previousPage: "Previous Page")
        openLinkedPage()
        tapNativeBack()
        assertFullyContained(commentsList, in: app)
        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(commentsList)
    }

    private var readerWebView: XCUIElement {
        app.webViews[AccessibilityIdentifier.Browser.reader]
    }

    private func showReader() {
        assertHittable(app.buttons["Show Reader"].firstMatch, timeout: 15).tap()
        assertHasVisibleIntersection(readerWebView, in: app, timeout: 10)
        XCTAssertTrue(app.buttons["Hide Reader"].firstMatch.exists)
    }

    func testReaderModeLifecycleAndNavigation() throws {
        try launchPageHistory(route: .story(postID: screenshotPostID, presentation: .collapsedBrowser))
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 45)
        let siteMenu = app.webViews.buttons["Fixture site menu"].firstMatch
        XCTAssertTrue(siteMenu.exists)

        // Reader covers the page, and covered page controls are no longer reachable.
        showReader()
        attachScreenshot("Reader mode active")
        waitForNonExistence(siteMenu, timeout: 3)

        // Reader survives expanding and collapsing the comments sheet.
        assertHittable(collapsedCommentsHeader).tap()
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        collapseCommentsByTappingTitle()
        assertHasVisibleIntersection(readerWebView, in: app)

        // Links tapped inside Reader open in the underlying page and exit Reader.
        openLinkedPage()
        assertAbsent(readerWebView)

        // A leading-edge swipe in Reader navigates back in the underlying page history.
        showReader()
        edgeSwipeBack()
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 15)
        assertAbsent(readerWebView)
        XCTAssertTrue(siteMenu.waitForExistence(timeout: 5))

        // Hiding Reader restores the underlying page directly.
        showReader()
        assertHittable(app.buttons["Hide Reader"].firstMatch).tap()
        assertAbsent(readerWebView)
        XCTAssertTrue(siteMenu.waitForExistence(timeout: 5))

        // With no back history, a leading-edge swipe in Reader closes the story to the feed.
        showReader()
        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testPageHistorySwipesStartAtScreenEdgeInLandscape() throws {
        let orientations = [UIDeviceOrientation.landscapeLeft, .landscapeRight]
        try launchPageHistory(
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser),
            orientation: orientations[0]
        )
        openLinkedPage()
        guard !hasVisibleIntersection(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app) else {
            throw XCTSkip("Requires compact width")
        }
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            waitForFrameToSettle(linkedPageHeading, timeout: 5)
            if !isIPhoneDuoSimulator {
                assertPageIgnoresSideMargin()
            }
            assertEdgeSwipeUncovers(.article)
        }
        assertHittable(app.webViews.links["Return to article"].firstMatch).tap()
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 15)
        for orientation in orientations {
            XCUIDevice.shared.orientation = orientation
            waitForFrameToSettle(linkedPageLink, timeout: 5)
            assertEdgeSwipeUncovers(.linked)
        }

        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testSwipeToCollapseThread() throws {
        // 1. Mid-thread row swipe collapses and aligns thread root to top.
        launchApp(linkBrowserMode: .inAppBrowser)
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8))
        let list = assertHasVisibleIntersection(commentsList, in: app)

        let rootComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        let childComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleChildCommentID)]
        scroll(list, untilVisible: rootComment)
        guard let swipeFrame = positionCommentForSwipe(rootComment, in: list) else {
            addVisibilityFailureDiagnostics(for: rootComment, in: list)
            XCTFail("Could not place the comment in the unobscured swipe area")
            return
        }
        XCTAssertTrue(childComment.exists)
        swipeToCollapse(rootComment, id: UITestFixtureReference.collapsibleRootCommentID)
        waitForNonExistence(childComment, timeout: 2)
        assertHasVisibleIntersection(rootComment, in: list)
        assertThreadAtTop(rootComment, in: list)
        XCTAssertLessThan(rootComment.frame.minY, swipeFrame.minY)

        // 2. Swiping a thread near the end aligns cleanly without leftover scroll range, then restores on expand.
        edgeSwipeBack()
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8))
        let nearEndList = assertHasVisibleIntersection(commentsList, in: app)
        let id = UITestFixtureReference.laterScreenshotCommentID
        let endRoot = app.buttons[AccessibilityIdentifier.Comments.comment(id)]
        scroll(nearEndList, untilVisible: endRoot)
        let expanded = try XCTUnwrap(positionCommentForSwipe(endRoot, in: nearEndList))
        swipeToCollapse(endRoot, id: id)
        assertThreadAtTop(endRoot, in: nearEndList)
        XCTAssertLessThan(endRoot.frame.height, expanded.height)
        nearEndList.swipeUp()
        assertThreadAtTop(endRoot, in: nearEndList)
        endRoot.tap()
        XCTAssertNotNil(waitForStableFrame(of: endRoot, timeout: 4) { abs($0.height - expanded.height) <= 2 })
        nearEndList.swipeUp()
        assertHittable(endRoot)
    }

    func testSwipingDeepReplyReturnsToOffscreenThreadRoot() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: largeCommentsPostID),
            fixtureProfile: .stress
        ))
        let list = assertHasVisibleIntersection(commentsList, in: app)
        let root = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeCollapsibleRootCommentID)
        ]
        let reply = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.largeDeepReplyID)]
        scroll(list, untilVisible: reply)
        _ = try XCTUnwrap(positionCommentForSwipe(reply, in: list))
        XCTAssertFalse(hasVisibleIntersection(root, in: list))

        swipeToCollapse(reply, id: UITestFixtureReference.largeDeepReplyID)
        waitForNonExistence(reply, timeout: 3)
        assertThreadAtTop(root, in: list)
    }

    // MARK: - Helpers

    private var linkedPageLink: XCUIElement {
        app.webViews.links["Open linked page"].firstMatch
    }

    private var linkedPageHeading: XCUIElement {
        app.webViews.staticTexts["Linked page content"].firstMatch
    }

    private func launchPageHistory(
        route: UITestLaunchConfiguration.Route,
        orientation: UIDeviceOrientation = .portrait
    ) throws {
        guard UIDevice.current.userInterfaceIdiom == .phone, !isIPhoneDuoSimulator || orientation.isLandscape else {
            throw XCTSkip("Requires standard iPhone browser controls")
        }
        XCUIDevice.shared.orientation = orientation
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        try launchServedArticle(configuration: .init(browserMode: .customBrowser, route: route, articleSource: .live))
    }

    private func openLinkedPage() {
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 45)
        assertHittable(linkedPageLink).tap()
        assertHasVisibleIntersection(linkedPageHeading, in: app, timeout: 15)
    }

    private func assertPageHistoryTakesEdgeSwipe(previousPage: String) {
        openLinkedPage()
        assertEdgeSwipeUncovers(.article)
        assertHittable(app.buttons[previousPage].firstMatch).tap()
        assertHasVisibleIntersection(linkedPageLink, in: app, timeout: 15)
        assertEdgeSwipeUncovers(.linked)
    }

    private func assertPageIgnoresSideMargin() {
        let margin = app.webViews.firstMatch.frame.minX - app.frame.minX
        guard margin > 10 else { return }
        let startY = linkedPageHeading.frame.minY
        let edge = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: margin / 2, dy: 0))
        let link = app.webViews.links["Return to article"].firstMatch
        edge.withOffset(CGVector(dx: 0, dy: link.frame.midY - app.frame.minY)).tap()
        let height = app.frame.height
        edge.withOffset(CGVector(dx: 0, dy: height * 0.65)).press(
            forDuration: 0.1, thenDragTo: edge.withOffset(CGVector(dx: 0, dy: height * 0.35))
        )
        assertHasVisibleIntersection(linkedPageHeading, in: app)
        XCTAssertEqual(linkedPageHeading.frame.minY, startY, accuracy: 2)
    }

    private enum ServedPage: String {
        case article, linked
    }

    private func assertEdgeSwipeUncovers(
        _ page: ServedPage,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertLessThan(visibleShare(of: page, in: XCUIScreen.main.screenshot()), 0.05, file: file, line: line)
        var screenshots: [XCUIScreenshot] = []
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { screenshots.append(XCUIScreen.main.screenshot()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        let isBack = page == .article
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: isBack ? 0 : 1, dy: 0.5))
            .withOffset(CGVector(dx: isBack ? 0 : -1, dy: 0))
        edge.press(
            forDuration: 0.1,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: isBack ? 0.75 : 0.25, dy: 0.5)),
            withVelocity: .slow,
            thenHoldForDuration: 1
        )
        timer.invalidate()

        let furthest = screenshots.map { visibleShare(of: page, in: $0) }.max() ?? 0
        XCTAssertGreaterThan(
            furthest, 0.25,
            "Expected the swipe to uncover the \(page.rawValue) page", file: file, line: line
        )
    }

    private func visibleShare(of page: ServedPage, in screenshot: XCUIScreenshot) -> Double {
        let side = 64
        guard let image = screenshot.image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        let missingChannel = page == .article ? 2 : 0
        let matches = (0 ..< side * side).count { pixels[$0 * 4 + missingChannel] < 80 && pixels[$0 * 4 + 1] > 120 }
        return Double(matches) / Double(side * side)
    }

    private func tapNativeBack() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
        assertHittable(back.firstMatch).tap()
    }

    private func assertThreadAtTop(_ root: XCUIElement, in list: XCUIElement) {
        let bar = app.navigationBars.firstMatch
        let contentTop = bar.exists ? max(list.frame.minY, bar.frame.maxY) : list.frame.minY
        guard waitForStableFrame(of: root, timeout: 10, condition: { abs($0.minY - contentTop) <= 8 }) != nil else {
            addVisibilityFailureDiagnostics(for: root, in: list)
            return XCTFail("Expected the collapsed root at \(contentTop), got \(root.frame)")
        }
        assertHittable(root)
    }

    private func swipeToCollapse(_ comment: XCUIElement, id: Int) {
        comment.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: comment.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.5)),
                withVelocity: .slow,
                thenHoldForDuration: 0.2
            )
        let collapseButton = app.buttons[AccessibilityIdentifier.Comments.collapseThreadAction(id)]
        assertHittable(collapseButton).tap()
    }

    private func positionCommentForSwipe(_ comment: XCUIElement, in list: XCUIElement) -> CGRect? {
        let listFrame = list.frame
        let navigationBar = app.navigationBars.firstMatch
        let minimumTop = listFrame.minY + 140
        let unobscuredTop = navigationBar.exists ? navigationBar.frame.maxY + 24 : minimumTop
        let safeTop = max(minimumTop, unobscuredTop)
        let safeBottom = listFrame.maxY - 120
        guard safeBottom > safeTop else { return nil }

        let swipeViewport = CGRect(
            x: listFrame.minX,
            y: safeTop,
            width: listFrame.width,
            height: safeBottom - safeTop
        )
        let targetY = swipeViewport.midY

        for _ in 0 ..< 8 {
            guard comment.exists else { return nil }
            let frame = comment.frame
            guard !frame.isEmpty, !frame.isNull else { return nil }

            if swipeViewport.contains(frame), abs(frame.midY - targetY) <= 48 {
                if let stableFrame = waitForStableFrame(of: comment, timeout: 1, condition: { candidate in
                    swipeViewport.contains(candidate) && abs(candidate.midY - targetY) <= 48
                }), comment.isHittable {
                    return stableFrame
                }
            }

            let offset = frame.midY - targetY
            guard abs(offset) > 48 else {
                waitForFrameToSettle(comment, timeout: 1)
                continue
            }

            let dragDistance = min(abs(offset), swipeViewport.height * 0.25)
            let direction: CGFloat = offset > 0 ? -1 : 1
            let startY = targetY - direction * dragDistance / 2
            let endY = targetY + direction * dragDistance / 2
            let start = list.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5,
                dy: (startY - listFrame.minY) / listFrame.height
            ))
            let end = list.coordinate(withNormalizedOffset: CGVector(
                dx: 0.5,
                dy: (endY - listFrame.minY) / listFrame.height
            ))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            waitForFrameToSettle(comment, timeout: 1)
        }

        return nil
    }
}
