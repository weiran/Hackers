import Domain
import Shared
import XCTest

@MainActor
// swiftlint:disable:next type_body_length
class HackersUITestCase: XCTestCase {
    let screenshotPostID = UITestFixtureReference.screenshotPostID
    let longCommentsPostID = UITestFixtureReference.longCommentsPostID
    let largeCommentsPostID = UITestFixtureReference.largeCommentsPostID
    let searchOnlyPostID = UITestFixtureReference.searchOnlyPostID
    var app: XCUIApplication!
    let safariArticleSent = DispatchSemaphore(value: 0)

    var isIPhoneDuoSimulator: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4"
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func launchApp(linkBrowserMode: LinkBrowserMode = .customBrowser) {
        launchApp(configuration: UITestLaunchConfiguration(browserMode: linkBrowserMode))
    }

    func launchApp(
        configuration: UITestLaunchConfiguration,
        safariPort: UInt16? = nil,
        secondSafariPort: UInt16? = nil,
        longThread: Bool = false,
        threadStorage: UUID? = nil,
        historyStorage: UUID? = nil,
        delayedReplyID: Int? = nil
    ) {
        app = XCUIApplication(bundleIdentifier: "com.weiranzhang.Hackers")
        for (key, value) in configuration.environment {
            app.launchEnvironment[key] = value
        }
        if let threadStorage { app.launchEnvironment["UITEST_THREAD_STORAGE"] = threadStorage.uuidString }
        if let historyStorage { app.launchEnvironment["UITEST_HISTORY_STORAGE"] = historyStorage.uuidString }
        if let delayedReplyID { app.launchEnvironment["UITEST_DELAYED_REPLY"] = String(delayedReplyID) }
        if let safariPort {
            app.launchEnvironment[longThread ? "UITEST_THREAD_PORT" : "UITEST_SAFARI_PORT"] = String(safariPort)
        }
        if let secondSafariPort {
            app.launchEnvironment["UITEST_THREAD_PORT"] = String(secondSafariPort)
        }
        app.launch()
    }

    var commentsList: XCUIElement {
        app.scrollViews.matching(identifier: AccessibilityIdentifier.Comments.list).firstMatch
    }

    var collapsedCommentsHeader: XCUIElement {
        app.otherElements
            .matching(identifier: AccessibilityIdentifier.Browser.collapsedCommentsHeader)
            .firstMatch
    }

    var commentsSheetHandle: XCUIElement {
        app.otherElements
            .matching(identifier: AccessibilityIdentifier.Browser.commentsSheetHandle)
            .firstMatch
    }

    var expandedCommentsTitle: XCUIElement {
        app.buttons.matching(identifier: AccessibilityIdentifier.Browser.expandedCommentsTitle).firstMatch
    }

    var browserView: XCUIElement {
        app.otherElements.matching(identifier: AccessibilityIdentifier.Browser.view).firstMatch
    }

    func attachScreenshot(_ name: String) {
        // App captures can be cropped after a Duo rotation. The inactive display cannot be captured.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func feedMenu(_ title: String) -> XCUIElement {
        // UIKit appends “Actions Menu” to the visible navigation title on some runtimes.
        app.navigationBars[title].buttons.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title + ",")
        ).firstMatch
    }

    func selectDestination(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        if UIDevice.current.userInterfaceIdiom == .pad {
            assertHittable(app.buttons["Show Sidebar"], file: file, line: line).tap()
        }
        assertHittable(app.buttons[name].firstMatch, file: file, line: line).tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            assertHittable(app.buttons["Show Sidebar"], file: file, line: line)
        }
    }

    func tapPost(_ post: XCUIElement) {
        let frame = post.frame
        tapAbsolutePoint(x: frame.midX, y: frame.midY)
    }

    func collapseCommentsByTappingTitle() {
        // The bar title only appears once the comments have been scrolled;
        // bring it in like a reader would before tapping it to collapse.
        if !expandedCommentsTitle.isHittable {
            commentsList.swipeUp()
        }
        // The glass title is visible before XCTest reports a hit point.
        // Use its settled frame and confirm that the sheet actually moved.
        let viewport = app.frame
        guard let frame = waitForStableFrame(of: expandedCommentsTitle, timeout: 8, condition: {
            viewport.contains($0)
        }) else {
            addVisibilityFailureDiagnostics(for: expandedCommentsTitle, in: app)
            return XCTFail("Expected the expanded comments title to settle")
        }
        tapAbsolutePoint(x: frame.maxX - 12, y: frame.midY)
        // Both headers can remain in the accessibility tree during the transition.
        waitForFrameMinY(of: commentsSheetHandle, greaterThan: viewport.midY, timeout: 8)
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
    }

    func assertFixtureArticleLoaded(
        text: String = "A focused read with the story, context, and conversation kept in one place.",
        timeout: TimeInterval = 45,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // A WKWebView exists before its content process renders the document.
        let article = app.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        let content = article.staticTexts[text]
        assertHasVisibleIntersection(content, in: article, timeout: timeout, file: file, line: line)
    }

    func tapAbsolutePoint(x absoluteX: CGFloat, y absoluteY: CGFloat) {
        let origin = app.frame.origin
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: absoluteX - origin.x, dy: absoluteY - origin.y))
            .tap()
    }

    @discardableResult
    func assertHittable(
        _ element: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        // Let XCTest resolve the hit point. Geometry assertions are separate because
        // a visible label may not be interactive and a visible button may be covered.
        if !element.wait(for: \.isHittable, toEqual: true, timeout: timeout) {
            addVisibilityFailureDiagnostics(for: element, in: app)
            XCTFail("Expected a hittable element: \(element)", file: file, line: line)
        }
        return element
    }

    @discardableResult
    func assertFullyContained(
        _ element: XCUIElement,
        in container: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        guard let candidate = waitForRenderedCandidate(
            matching: element,
            in: container,
            timeout: timeout,
            requiresFullContainment: true
        ) else {
            addVisibilityFailureDiagnostics(for: element, in: container)
            XCTFail(
                "Expected element to become contained in \(container): \(element)",
                file: file,
                line: line
            )
            return element
        }
        return candidate
    }

    @discardableResult
    func assertHasVisibleIntersection(
        _ element: XCUIElement,
        in container: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> XCUIElement {
        guard let candidate = waitForRenderedCandidate(
            matching: element,
            in: container,
            timeout: timeout
        ) else {
            addVisibilityFailureDiagnostics(for: element, in: container)
            XCTFail(
                "Expected element to become meaningfully visible in \(container): \(element)",
                file: file,
                line: line
            )
            return element
        }
        return candidate
    }

    func assertAbsent(
        _ element: XCUIElement,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        waitForNonExistence(element, timeout: timeout, file: file, line: line)
    }

    func assertNotVisible(
        _ element: XCUIElement,
        in container: XCUIElement,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var hiddenSamples = 0
        let hidden = poll(until: .now.advanced(by: .seconds(timeout))) {
            hiddenSamples = hasVisibleIntersection(element, in: container) ? 0 : hiddenSamples + 1
            return hiddenSamples >= 3
        }
        XCTAssertTrue(hidden, "Expected element to disappear: \(element)", file: file, line: line)
    }

    func hasVisibleIntersection(_ element: XCUIElement, in container: XCUIElement) -> Bool {
        guard element.exists, container === app || container.exists else { return false }
        return isMeaningfullyVisible(element.frame, in: container.frame)
    }

    /// Controlled half-viewport drags instead of `swipeUp()` flings: fling
    /// momentum outlives the settle window, so the visibility check runs
    /// mid-scroll and a repeat swipe pushes the target further away.
    func scroll(
        _ container: XCUIElement,
        untilVisible element: XCUIElement,
        maxDrags: Int = 8,
        horizontalOffset: CGFloat = 0.5
    ) {
        let start = container.coordinate(withNormalizedOffset: CGVector(dx: horizontalOffset, dy: 0.78))
        let end = container.coordinate(withNormalizedOffset: CGVector(dx: horizontalOffset, dy: 0.28))
        for _ in 0 ..< maxDrags {
            if hasVisibleIntersection(element, in: container) { return }
            start.press(forDuration: 0.05, thenDragTo: end)
            waitForFrameToSettle(element, timeout: 1)
        }
    }

    func scrollCustomBrowserComments(untilVisible element: XCUIElement, maxDrags: Int = 8) {
        scroll(app, untilVisible: element, maxDrags: maxDrags)
    }

    func dragCustomBrowserCommentsUp(count: Int) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        for _ in 0 ..< count {
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        waitForFrameToSettle(commentsList, timeout: 2)
    }

    func waitForNonExistence(
        _ element: XCUIElement,
        timeout: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element.waitForNonExistence(timeout: timeout),
            "Expected every matching element to disappear: \(element)",
            file: file,
            line: line
        )
    }

    func waitForFrameMinY(of element: XCUIElement, greaterThan threshold: CGFloat, timeout: TimeInterval) {
        let frame = waitForStableFrame(of: element, timeout: timeout) { $0.minY > threshold }
        XCTAssertNotNil(frame, "Expected a stable frame below \(threshold): \(element)")
    }

    func waitForFrameMaxY(of element: XCUIElement, lessThan threshold: CGFloat, timeout: TimeInterval) {
        let frame = waitForStableFrame(of: element, timeout: timeout) { $0.maxY < threshold }
        XCTAssertNotNil(frame, "Expected a stable frame above \(threshold): \(element)")
    }

    func waitForFrameToSettle(_ element: XCUIElement, timeout: TimeInterval) {
        _ = waitForStableFrame(of: element, timeout: timeout) { _ in true }
    }

    // Use a monotonic budget for observations only. Never replay an interaction.
    // A synchronous XCTest query can overrun the budget, so check it before
    // starting another observation. Xcode enforces the outer test deadline.
    private func poll(until deadline: ContinuousClock.Instant, matches: () -> Bool) -> Bool {
        repeat {
            if matches() { return true }
            guard ContinuousClock.now < deadline else { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while ContinuousClock.now < deadline
        return false
    }

    private func waitForRenderedCandidate(
        matching element: XCUIElement,
        in container: XCUIElement,
        timeout: TimeInterval,
        requiresFullContainment: Bool = false
    ) -> XCUIElement? {
        // A late WebKit document should wait in XCTest instead of repeatedly
        // fetching the web view hierarchy while the page is blank.
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        guard element.waitForExistence(timeout: timeout) else { return nil }
        let visible = poll(until: deadline) {
            guard container === app || container.exists,
                  let frame = try? element.snapshot().frame, !frame.isEmpty else { return false }
            let bounds = container.frame
            if requiresFullContainment {
                return bounds.insetBy(dx: -1, dy: -1).contains(frame)
            }
            return isMeaningfullyVisible(frame, in: bounds)
        }
        return visible ? element : nil
    }

    func addVisibilityFailureDiagnostics(for element: XCUIElement, in container: XCUIElement) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Visibility assertion failure"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let details = XCTAttachment(string: "Element: \(element)\nContainer: \(container)")
        details.name = "Visibility assertion targets"
        details.lifetime = .keepAlways
        add(details)
    }

    func waitForStableFrame(
        of element: XCUIElement,
        timeout: TimeInterval,
        condition: (CGRect) -> Bool
    ) -> CGRect? {
        var previous: CGRect?
        let stable = poll(until: .now.advanced(by: .seconds(timeout))) {
            guard element.exists else {
                previous = nil
                return false
            }
            let frame = element.frame
            guard !frame.isEmpty, condition(frame) else {
                previous = nil
                return false
            }
            defer { previous = frame }
            return previous.map { framesAreStable($0, frame) } ?? false
        }
        return stable ? previous : nil
    }

    func isMeaningfullyVisible(_ frame: CGRect, in containerFrame: CGRect) -> Bool {
        guard !frame.isEmpty, !frame.isNull, !containerFrame.isEmpty, !containerFrame.isNull else {
            return false
        }
        let intersection = frame.intersection(containerFrame)
        guard !intersection.isNull, !intersection.isEmpty else { return false }
        let visibleFraction = (intersection.width * intersection.height) / (frame.width * frame.height)
        return intersection.width >= min(frame.width, 20)
            && intersection.height >= min(frame.height, 20)
            && visibleFraction >= 0.2
    }

    func framesAreStable(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 1
            && abs(lhs.minY - rhs.minY) <= 1
            && abs(lhs.width - rhs.width) <= 1
            && abs(lhs.height - rhs.height) <= 1
    }

    func edgeSwipeBack() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.press(
            forDuration: 0.1,
            thenDragTo: end,
            withVelocity: .slow,
            thenHoldForDuration: 0.1
        )
    }

}
