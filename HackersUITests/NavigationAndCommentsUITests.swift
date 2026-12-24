import Domain
import Shared
import XCTest

@MainActor
final class NavigationAndCommentsUITests: HackersUITestCase {
    func testSystemBackSwipeFromCustomBrowserCollapsedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(app.otherElements[AccessibilityIdentifier.Browser.view], in: app)
        collapseCommentsByTappingTitle()
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        edgeSwipeBack()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testSystemBackSwipeFromCustomBrowserExpandedComments() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(browserView, in: app)
        assertHasVisibleIntersection(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)], in: app)

        edgeSwipeBack()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testPageHistoryTakesEdgeSwipeBeforeStoryBrowserCloses() throws {
        try launchPageHistory(route: .story(postID: screenshotPostID, presentation: .collapsedBrowser))
        assertPageHistoryTakesEdgeSwipe(previousPage: "Back")

        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testPageHistoryTakesEdgeSwipeBeforePushedBrowserCloses() throws {
        try launchPageHistory(route: .comments(postID: screenshotPostID))
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        tapAbsolutePoint(x: title.frame.midX, y: title.frame.midY)
        assertPageHistoryTakesEdgeSwipe(previousPage: "Previous Page")

        edgeSwipeBack()
        assertFullyContained(commentsList, in: app)
        assertAbsent(linkedPageLink)
    }

    func testPageHistorySwipesStartAtScreenEdgeInLandscape() throws {
        // The page itself stops short of the camera, and of an iPhone Duo's vertical bar.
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

    func testEdgeSwipeClosesExpandedCommentsDespitePageHistory() throws {
        try launchPageHistory(route: .story(postID: screenshotPostID, presentation: .collapsedBrowser))
        openLinkedPage()
        assertHittable(collapsedCommentsHeader).tap()
        assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)],
            in: app
        )

        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(browserView)
    }

    func testClosingBrowserWithPageHistoryKeepsSystemBackSwipe() throws {
        try launchPageHistory(route: .comments(postID: screenshotPostID))
        let title = assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
        tapAbsolutePoint(x: title.frame.midX, y: title.frame.midY)
        openLinkedPage()
        // The explicit Back button still closes the browser, wherever the page history is.
        tapNativeBack()
        assertFullyContained(commentsList, in: app)

        edgeSwipeBack()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(commentsList)
    }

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

    /// Leaves the browser on its first page.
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

    /// XCTest drags end at rest, which WebKit cancels in Safari too, so a test can't finish this
    /// swipe. Look for the page it uncovers while the finger is still down.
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

        let frames = screenshots.map { (screenshot: $0, share: visibleShare(of: page, in: $0)) }
        let furthest = frames.max { $0.share < $1.share }
        if let furthest {
            let attachment = XCTAttachment(screenshot: furthest.screenshot)
            attachment.name = "Swipe to \(page.rawValue) page"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertGreaterThan(
            furthest?.share ?? 0, 0.25,
            "Expected the swipe to uncover the \(page.rawValue) page", file: file, line: line
        )
    }

    /// How much of the screen a served page's background fills: yellow for the article, blue for the linked page.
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

    func testSystemBackSwipeFromComments() throws {
        launchApp(linkBrowserMode: .inAppBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(commentsList, in: app)
        edgeSwipeBack()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app)
        assertAbsent(commentsList)
    }

    func testFeedArticleBackReturnsToTopAfterViewingAnotherThread() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Requires compact iPhone navigation") }
        XCUIDevice.shared.orientation = .portrait
        try launchInAppThread()

        let top = app.navigationBars.buttons["Top"]
        let storyA = app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        let storyB = app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)]
        assertHittable(top)
        tapPost(assertHittable(storyA))
        assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)],
            in: commentsList
        )
        tapNativeBack()

        assertHittable(top)
        let row = assertHittable(storyB)
        // The leading thumbnail opens the article. The rest of the row opens comments.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        if #available(iOS 27.3, *) {
            try dismissSafariArticle()
        } else {
            assertFixtureArticleLoaded(text: "Cloudflare Turnstile requiring fingerprintable WebGL")
            tapNativeBack()
        }

        assertHittable(top)
        assertHittable(storyB)
        assertAbsent(commentsList)
    }

    func testArticleBackRestoresScrolledComments() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Requires compact iPhone navigation") }
        XCUIDevice.shared.orientation = .portrait
        try launchInAppThread()
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)]))

        let anchor = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        assertFullyContained(commentsList, in: app)
        scroll(commentsList, untilVisible: anchor)
        let title = "Cloudflare Turnstile requiring fingerprintable WebGL"
        let titleButton = assertHittable(app.navigationBars.buttons[title])
        let before = try XCTUnwrap(waitForStableFrame(of: anchor, timeout: 5) { _ in true })
        titleButton.tap()
        if #available(iOS 27.3, *) {
            try dismissSafariArticle()
        } else {
            assertFixtureArticleLoaded(text: title)
            tapNativeBack()
        }

        assertHasVisibleIntersection(anchor, in: commentsList)
        XCTAssertNotNil(waitForStableFrame(of: anchor, timeout: 5) { abs($0.minY - before.minY) <= 4 })
    }

    private func launchInAppThread() throws {
        if #available(iOS 27.3, *) {
            try launchSafariArticle(longThread: true)
        } else {
            launchApp(linkBrowserMode: .inAppBrowser)
        }
    }

    private func tapNativeBack() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
        assertHittable(back.firstMatch).tap()
    }

    func testOpenCommentsFromFeed() throws {
        launchApp(linkBrowserMode: .inAppBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(commentsList, in: app)
        assertHasVisibleIntersection(app.staticTexts["Swift 6.2 Released"], in: commentsList)
        assertHasVisibleIntersection(app.staticTexts["manakov_dev"], in: commentsList)
        assertHasVisibleIntersection(
            app.staticTexts["Swift 6.2 feels focused on making concurrency diagnostics more practical without giving up the safety model."],
            in: commentsList
        )
    }

    func testTapCommentAuthorOpensProfileWithoutCollapsingThread() throws {
        launchApp(configuration: .init(route: .comments(postID: screenshotPostID)))
        let row = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.secondReplyTargetCommentID)]
        let reply = app.staticTexts["tinythinkpad"]
        assertHasVisibleIntersection(reply, in: commentsList, timeout: 8)
        assertHittable(app.staticTexts["lexicality"]).tap()
        assertHittable(app.segmentedControls["profile.history"].buttons["Posts"])
        XCTAssertTrue(app.staticTexts["lexicality"].exists)
        attachScreenshot("Profile from username")
        edgeSwipeBack()
        assertHasVisibleIntersection(reply, in: commentsList)
        assertHittable(row)
        tapAbsolutePoint(x: row.frame.midX, y: row.frame.minY + 54)
        waitForNonExistence(reply, timeout: 3)
        assertHasVisibleIntersection(row, in: commentsList)
    }

    func testCommentsRecoverFromInterruptedPageWithoutInteraction() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            failFirstCommentLoad: true
        ))
        tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]))

        let secondPage = app.staticTexts["lexicality"].firstMatch
        let recovered = secondPage.waitForExistence(timeout: 8)
        let result = XCTAttachment(screenshot: app.screenshot())
        result.name = "Comments after the page request was interrupted"
        result.lifetime = .keepAlways
        add(result)
        XCTAssertTrue(recovered, "The second page should appear without tapping a recovery control.")
        assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)],
            in: commentsList
        )
        assertHasVisibleIntersection(secondPage, in: commentsList)
        assertAbsent(app.buttons["Retry"])
        assertAbsent(app.staticTexts["No comments yet"].firstMatch)
    }

    func testSuccessfulEmptyThreadShowsNoComments() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: UITestFixtureReference.jobPostID)
        ))

        assertHasVisibleIntersection(app.staticTexts["No comments yet"].firstMatch, in: commentsList)
        assertAbsent(app.buttons["Retry"])
    }

    func testLaunchesDirectCommentsRoute() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: screenshotPostID)
        ))

        assertFullyContained(commentsList, in: app, timeout: 8)
        assertHasVisibleIntersection(app.staticTexts["Swift 6.2 Released"], in: commentsList)
        assertHasVisibleIntersection(app.staticTexts["manakov_dev"], in: commentsList)
    }

    func testLaunchesDirectCollapsedStoryRoute() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: screenshotPostID, presentation: .collapsedBrowser)
        ))

        assertHasVisibleIntersection(browserView, in: app, timeout: 8)
        assertFixtureArticleLoaded(text: "Swift 6.2 Released")
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
    }

    func testLaunchesDirectExpandedStoryRoute() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: longCommentsPostID, presentation: .expandedComments)
        ))

        assertFullyContained(browserView, in: app, timeout: 8)
        assertHasVisibleIntersection(expandedCommentsTitle, in: app)
        assertHasVisibleIntersection(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)], in: app)
    }

    func testNextCommentButtonStartsAtFirstCommentThenAdvances() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .customBrowser,
            route: .story(postID: longCommentsPostID, presentation: .expandedComments)
        ))

        let nextCommentButton = assertHittable(app.buttons[AccessibilityIdentifier.Comments.nextCommentButton], timeout: 8)
        let firstComment = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: app
        )
        let secondComment = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.secondLongRootCommentID)],
            in: app
        )

        let initialFirstMinY = firstComment.frame.minY
        nextCommentButton.tap()
        let firstTargetFrame = waitForStableFrame(of: firstComment, timeout: 5) {
            $0.minY < initialFirstMinY - 40
        }
        XCTAssertNotNil(firstTargetFrame, "The first press should align the first comment")
        assertFullyContained(firstComment, in: app)

        let initialSecondMinY = secondComment.frame.minY
        nextCommentButton.tap()
        let secondTargetFrame = waitForStableFrame(of: secondComment, timeout: 5) {
            $0.minY < initialSecondMinY - 40
        }
        XCTAssertNotNil(secondTargetFrame, "The next press should advance to the second comment")
    }

    func testCollapsingCommentKeepsRootContextAvailable() throws {
        launchApp(linkBrowserMode: .inAppBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let list = commentsList
        assertHasVisibleIntersection(list, in: app)

        var rootComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        let childComment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleChildCommentID)]
        scroll(list, untilVisible: rootComment)
        rootComment = assertHasVisibleIntersection(rootComment, in: list)
        XCTAssertTrue(childComment.exists)

        rootComment.tap()
        waitForNonExistence(childComment, timeout: 2)
        rootComment = assertHasVisibleIntersection(rootComment, in: list)

        rootComment.press(forDuration: 1)
        assertHittable(app.buttons["Copy"].firstMatch)
        assertHasVisibleIntersection(app.buttons["Share"].firstMatch, in: app)
    }

    func testRememberCollapsedThreadsAcrossLaunches() throws {
        launchApp(configuration: .init(browserMode: .inAppBrowser), threadStorage: UUID())

        let root = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)]
        let child = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleChildCommentID)]
        func openStory() {
            tapPost(assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8))
            let list = assertHasVisibleIntersection(commentsList, in: app)
            scroll(list, untilVisible: root)
            let row = assertHasVisibleIntersection(root, in: list)
            if row.frame.maxY > list.frame.maxY - 140 {
                _ = positionCommentForSwipe(row, in: list)
            }
        }
        openStory()
        XCTAssertTrue(child.exists)
        root.tap()
        waitForNonExistence(child, timeout: 3)
        attachScreenshot("Collapsed before relaunch")
        app.terminate()
        app.launch()
        openStory()
        XCTAssertFalse(child.exists)
        attachScreenshot("Collapsed after relaunch")
        root.tap()
        scroll(commentsList, untilVisible: child)
        assertHasVisibleIntersection(child, in: commentsList)
        app.terminate()
        app.launch()
        openStory()
        scroll(commentsList, untilVisible: child)
        assertHasVisibleIntersection(child, in: commentsList)
        attachScreenshot("Expanded after relaunch")
    }

    func testSwipingCommentRowCollapsesThread() throws {
        launchApp(linkBrowserMode: .inAppBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)], timeout: 8)
        tapPost(post)

        let list = commentsList
        assertHasVisibleIntersection(list, in: app)

        let rootComment = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleRootCommentID)
        ]
        let childComment = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.collapsibleChildCommentID)
        ]
        scroll(list, untilVisible: rootComment)

        guard let swipeFrame = positionCommentForSwipe(rootComment, in: list) else {
            addVisibilityFailureDiagnostics(for: rootComment, in: list)
            XCTFail("""
            Could not place the comment in the unobscured swipe area.
            row: \(rootComment.frame), list: \(list.frame), navigation bar: \(app.navigationBars.firstMatch.frame)
            """)
            return
        }
        XCTAssertTrue(childComment.exists)

        swipeToCollapse(rootComment, id: UITestFixtureReference.collapsibleRootCommentID)
        waitForNonExistence(childComment, timeout: 2)
        assertHasVisibleIntersection(rootComment, in: list)
        assertThreadAtTop(rootComment, in: list)
        XCTAssertLessThan(rootComment.frame.minY, swipeFrame.minY)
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
        attachScreenshot("Deep reply before swipe")

        swipeToCollapse(reply, id: UITestFixtureReference.largeDeepReplyID)
        waitForNonExistence(reply, timeout: 3)
        assertThreadAtTop(root, in: list)
        attachScreenshot("Thread root after swipe")
    }

    func testSwipingNearEndAlignsCollapsedThread() throws {
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: screenshotPostID)
        ))
        let list = assertHasVisibleIntersection(commentsList, in: app)
        let id = UITestFixtureReference.laterScreenshotCommentID
        let root = app.buttons[AccessibilityIdentifier.Comments.comment(id)]
        scroll(list, untilVisible: root)
        let expanded = try XCTUnwrap(positionCommentForSwipe(root, in: list))
        attachScreenshot("Near end before swipe")
        swipeToCollapse(root, id: id)
        assertThreadAtTop(root, in: list)
        XCTAssertLessThan(root.frame.height, expanded.height)
        attachScreenshot("Near end after swipe")

        // No extra scroll range should remain below the aligned root.
        list.swipeUp()
        assertThreadAtTop(root, in: list)

        // The last few comments should fill the available space again on expansion.
        root.tap()
        let restored = waitForStableFrame(of: root, timeout: 4) { abs($0.height - expanded.height) <= 2 }
        XCTAssertNotNil(restored)
        list.swipeUp()
        assertHittable(root)
        attachScreenshot("Near end after expansion")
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
        // Reveal the trailing action with a deliberate partial swipe. Keeping
        // the drag short and slow avoids making the full-swipe action an alternate
        // outcome of this test.
        // Start inside the row, away from the system's edge-gesture region.
        comment.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: comment.coordinate(withNormalizedOffset: CGVector(dx: 0.33, dy: 0.5)),
                withVelocity: .slow,
                thenHoldForDuration: 0.2
            )

        // The revealed action's label is duplicated by the system ("Collapse
        // Thread, Collapse Thread"), so query by identifier instead.
        let collapseButton = app.buttons[
            AccessibilityIdentifier.Comments.collapseThreadAction(id)
        ]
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

extension NavigationAndCommentsUITests {
    func testPlainURLInSubmissionOpensLinkedDiscussion() throws {
        let postID = UITestFixtureReference.askPostID
        launchApp(configuration: UITestLaunchConfiguration(
            browserMode: .inAppBrowser,
            route: .comments(postID: postID)
        ))
        let body = assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(-postID)])
        attachScreenshot("Submission with plain URLs")
        // The row combines accessibility children. Tap the first line below the byline.
        tapAbsolutePoint(x: body.frame.minX + 80, y: body.frame.minY + 54)
        let linked = app.buttons[
            AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)
        ]
        assertHasVisibleIntersection(linked, in: commentsList, timeout: 8)
        attachScreenshot("Linked discussion")
    }
}
