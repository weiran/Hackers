import Domain
import Network
import Shared
import XCTest

@MainActor
final class FeedAndSettingsUITests: HackersUITestCase {
    func testSmokeLaunchFeedAndSettings() throws {
        launchApp()

        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)
        assertHasVisibleIntersection(app.staticTexts["Swift 6.2 Released"], in: feed)
        assertHasVisibleIntersection(app.staticTexts["Cloudflare Turnstile requiring fingerprintable WebGL"], in: feed)
        assertHasVisibleIntersection(
            app.staticTexts["United Airlines 767 returns to Newark after Bluetooth name sparks alert"],
            in: feed
        )

        let age = app.staticTexts["10 hours ago"]
        assertHasVisibleIntersection(age, in: feed)
        XCTAssertLessThan(age.frame.maxY, app.staticTexts["Swift 6.2 Released"].frame.minY)
        XCTAssertFalse(feed.buttons["swiftlang"].exists)

        attachScreenshot("Feed destinations")
        selectDestination("Bookmarks")
        assertHasVisibleIntersection(app.staticTexts["No bookmarks yet"], in: app)
        selectDestination("History")
        assertHasVisibleIntersection(app.staticTexts["No history yet"], in: app)
        openAccountMenu()
        let signIn = assertHittable(app.buttons["Sign In"])
        attachScreenshot("Account menu signed out")
        signIn.tap()
        assertHittable(app.textFields[AccessibilityIdentifier.Login.username])
        assertHittable(app.buttons[AccessibilityIdentifier.Login.close]).tap()
        openSettings()

        let settingsForm = app.collectionViews[AccessibilityIdentifier.Settings.form]
        assertFullyContained(settingsForm, in: app)
        assertHasVisibleIntersection(app.staticTexts["Settings"], in: app)
        assertHittable(app.switches[AccessibilityIdentifier.Settings.showThumbnails])
        assertHittable(app.switches[AccessibilityIdentifier.Settings.compactFeed])
        assertHasVisibleIntersection(
            app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Version")).firstMatch,
            in: settingsForm
        )

        let compact = app.switches[AccessibilityIdentifier.Settings.compactFeed]
        compact.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(compact.value as? String, "1")
        assertHittable(app.buttons["Show What's New"]).tap()
        assertHittable(app.buttons["Continue"]).tap()
        assertHittable(app.buttons["Close"]).tap()
        assertHittable(accountMenu)
        selectDestination("Feed")
        assertHasVisibleIntersection(age, in: feed)
        XCTAssertLessThan(age.frame.maxY, app.staticTexts["Swift 6.2 Released"].frame.minY)
        XCTAssertFalse(feed.buttons["swiftlang"].exists)
        // A squeezed count wraps, leaving its button no wider than a shorter count's.
        let shortCount = assertHittable(feed.buttons["202 comments"]).frame
        let longCount = assertHittable(feed.buttons["1,075 comments"]).frame
        XCTAssertGreaterThan(longCount.width, shortCount.width + 1)

        feed.swipeUp()
        attachScreenshot("Feed after scrolling")
    }

    func testWidgetRoutingAndInAppBrowserDismissal() throws {
        // system.open can expose the incoming comments before the navigation
        // controller finishes replacing the browser or dismissing Settings.
        func swipeBackFromLinkedDiscussion(_ capture: String) throws {
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            let back = app.buttons.matching(
                NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")
            ).firstMatch
            _ = try XCTUnwrap(waitForStableFrame(of: back, timeout: 5) { _ in back.isHittable })
            assertFullyContained(back, in: app)
            attachScreenshot(capture)
            edgeSwipeBack()
            assertHittable(feedMenu("Top"))
        }

        launchApp(linkBrowserMode: .customBrowser)
        selectDestination("Bookmarks")
        let route = "com.weiranzhang.Hackers://widget?id=\(screenshotPostID)"
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: route + "&source=news&open=discussion")))
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)])
        assertFullyContained(browserView, in: app)
        assertFullyContained(expandedCommentsTitle, in: app)
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded()

        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: route + "&source=bookmarks&open=article")))
        assertFixtureArticleLoaded()
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)

        let ask = "com.weiranzhang.Hackers://widget?id=\(UITestFixtureReference.askPostID)"
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: ask + "&source=ask&open=article")))
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList
        )
        XCTAssertFalse(browserView.exists)

        try swipeBackFromLinkedDiscussion("Discussion replacing widget article")
        selectDestination("History")
        openSettings()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close])
        let item = "com.weiranzhang.Hackers://item?id=\(longCommentsPostID)"
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: item)))
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)])
        try swipeBackFromLinkedDiscussion("Item link dismissing Settings")
        attachScreenshot("Feed after item and widget links")

        // Verify widget deep links dismiss and replace an open In-App Browser (SFSafariViewController).
        let firstSent = DispatchSemaphore(value: 0)
        let secondSent = DispatchSemaphore(value: 0)
        let firstPort = try startLoopbackArticleServer(
            title: "Swift 6.2 Released",
            body: "First Safari article content",
            onSent: { firstSent.signal() }
        )
        let secondPort = try startLoopbackArticleServer(
            title: "Cloudflare Turnstile",
            body: "Second Safari article content",
            onSent: { secondSent.signal() }
        )
        // Enable Reader so In-App Browser always presents SFSafariViewController across
        // both iOS 27.2 (CI) and iOS 27.3+ runtimes.
        launchApp(
            configuration: UITestLaunchConfiguration(browserMode: .inAppBrowser, safariReaderMode: true),
            safariPort: firstPort,
            secondSafariPort: secondPort
        )

        let close = app.buttons.matching(NSPredicate(
            format: "identifier == 'CancelBarItemButton' OR label == 'Done' OR label == 'Close'"
        )).firstMatch
        let firstArticleRoute = try XCTUnwrap(
            URL(string: "com.weiranzhang.Hackers://widget?id=\(screenshotPostID)&source=news&open=article")
        )
        let askDiscussionRoute = try XCTUnwrap(
            URL(string: "com.weiranzhang.Hackers://widget?id=\(UITestFixtureReference.askPostID)&source=ask&open=discussion")
        )
        let secondArticleRoute = try XCTUnwrap(
            URL(string: "com.weiranzhang.Hackers://widget?id=\(longCommentsPostID)&source=news&open=article")
        )

        XCUIDevice.shared.system.open(firstArticleRoute)
        XCTAssertTrue(close.waitForExistence(timeout: 60))
        XCTAssertEqual(firstSent.wait(timeout: .now() + 45), .success)
        let firstText = app.webViews.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "First Safari article content")
        ).firstMatch
        XCTAssertTrue(firstText.waitForExistence(timeout: 45))

        XCUIDevice.shared.system.open(askDiscussionRoute)
        assertAbsent(close, timeout: 10)
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList,
            timeout: 10
        )

        XCUIDevice.shared.system.open(firstArticleRoute)
        XCTAssertTrue(close.waitForExistence(timeout: 60))
        XCTAssertEqual(firstSent.wait(timeout: .now() + 45), .success)
        XCTAssertTrue(firstText.waitForExistence(timeout: 45))

        XCUIDevice.shared.system.open(secondArticleRoute)
        XCTAssertEqual(secondSent.wait(timeout: .now() + 45), .success)
        let secondText = app.webViews.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Second Safari article content")
        ).firstMatch
        XCTAssertTrue(secondText.waitForExistence(timeout: 45))

        let viewport = app.frame
        let frame = try XCTUnwrap(waitForStableFrame(of: close, timeout: 20) {
            isMeaningfullyVisible($0, in: viewport)
        })
        tapAbsolutePoint(x: frame.midX, y: frame.midY)
        assertAbsent(close, timeout: 8)
    }

    func testSafariReaderSettingAndPresentation() throws {
        try launchSafariArticle(reader: false)

        let (settings, picker) = openBrowserSettings()
        let reader = app.switches[AccessibilityIdentifier.Settings.safariReaderMode]
        scroll(settings, untilVisible: reader)
        try enableReader(reader)

        for mode in ["Embedded Browser", "System Browser"] {
            try selectBrowserMode(mode, using: picker)
            let nextRow = app.buttons[AccessibilityIdentifier.Settings.readPostsDisplay]
            scroll(settings, untilVisible: nextRow)
            assertHittable(nextRow)
            assertAbsent(reader)
        }

        try selectBrowserMode("In-App Browser", using: picker)
        scroll(settings, untilVisible: reader)
        XCTAssertEqual(assertHittable(reader).value as? String, "1")
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()

        selectDestination("Feed")
        let row = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)])
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        try dismissSafariArticle(reader: true)
        assertHittable(row)

        tapPost(row)
        let title = assertHasVisibleIntersection(
            commentsList.staticTexts["Swift 6.2 Released"],
            in: commentsList
        )
        tapAbsolutePoint(x: title.frame.midX, y: title.frame.midY)
        try dismissSafariArticle(reader: true)
        assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)],
            in: commentsList
        )

        if UIDevice.current.userInterfaceIdiom == .phone {
            let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'"))
            assertHittable(back.firstMatch).tap()
        }
        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Ask"]).tap()
        let askRow = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)])
        askRow.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList
        )
    }

    private func openBrowserSettings() -> (XCUIElement, XCUIElement) {
        openSettings()
        let settings = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
        let picker = app.buttons[AccessibilityIdentifier.Settings.linkBrowserMode]
        // Start beside the text-size slider on shorter screens.
        scroll(settings, untilVisible: picker, horizontalOffset: 0.08)
        return (settings, picker)
    }

    private func enableReader(_ reader: XCUIElement) throws {
        let toggle = assertHittable(reader)
        XCTAssertEqual(toggle.value as? String, "0")
        let frame = try XCTUnwrap(waitForStableFrame(of: toggle, timeout: 8) {
            self.app.frame.contains($0)
        })
        let x = frame.width > 100 ? 1 - 42 / frame.width : 0.5
        toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).press(forDuration: 0.2)
        let enabled = app.switches.matching(identifier: AccessibilityIdentifier.Settings.safariReaderMode)
            .matching(NSPredicate(format: "value == '1'")).firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 20), "Reader should be enabled after one press")
    }

    private func selectBrowserMode(_ mode: String, using picker: XCUIElement) throws {
        let viewport = app.frame
        _ = try XCTUnwrap(waitForStableFrame(of: picker, timeout: 10) { viewport.contains($0) })
        picker.press(forDuration: 0.2)
        assertHittable(app.buttons[mode]).tap()
        let selection = NSPredicate(format: "value == %@ OR label CONTAINS %@", mode, mode)
        let selected = app.buttons.matching(identifier: AccessibilityIdentifier.Settings.linkBrowserMode)
            .matching(selection).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 20), "Expected browser selection: \(mode)")
    }

    func testSearchByKeywordAndAuthor() throws {
        launchApp()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app, timeout: 8)
        selectDestination("Search")
        assertHittable(app.searchFields.firstMatch)
        attachScreenshot("Search field on entry")

        let author = app.buttons[AccessibilityIdentifier.Feed.searchAuthor]
        let clear = app.buttons[AccessibilityIdentifier.Feed.clearSearchAuthor]
        let alert = app.alerts["Filter by Author"]
        let field = alert.textFields["Username"]
        func applyAuthor() {
            // Typing can briefly move the alert as the software keyboard returns.
            let apply = alert.buttons["Apply"]
            XCTAssertTrue(apply.wait(for: \.isEnabled, toEqual: true, timeout: 5))
            XCTAssertNotNil(waitForStableFrame(of: apply, timeout: 5) { _ in true })
            assertHittable(apply).tap()
        }
        assertHittable(author).tap()
        assertHittable(field)
        XCTAssertFalse(alert.buttons["Apply"].isEnabled)
        field.typeText("swiftlang")
        applyAuthor()

        let results = app.collectionViews[AccessibilityIdentifier.Feed.searchResults]
        let migration = results.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)]
        let release = results.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHasVisibleIntersection(migration, in: results)
        assertHasVisibleIntersection(release, in: results)

        assertHittable(app.buttons[AccessibilityIdentifier.Feed.searchSortMenu]).tap()
        assertHittable(app.buttons["Recent"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.searchDateMenu]).tap()
        assertHittable(app.buttons["Past Week"]).tap()
        assertHittable(clear)

        let search = assertHittable(app.searchFields.firstMatch)
        search.tap()
        search.typeText("Migration")
        assertHasVisibleIntersection(migration, in: results)
        assertAbsent(release)

        // Opening a search result loads its article in the browser.
        tapPost(migration)
        assertFullyContained(browserView, in: app, timeout: 8)
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
        edgeSwipeBack()

        assertHittable(clear).tap()
        assertAbsent(clear)
        assertHasVisibleIntersection(migration, in: results)
        XCTAssertEqual(search.value as? String, "Migration")

        assertHittable(author).tap()
        assertHittable(field).typeText("SwiftLang")
        applyAuthor()
        assertHasVisibleIntersection(app.staticTexts["Usernames are case sensitive."], in: app)

        assertHittable(clear).tap()
        assertHasVisibleIntersection(migration, in: results)
        attachScreenshot("Search with results")
        selectDestination("Feed")
        assertHittable(feedMenu("Top"))
        selectDestination("Search")
        assertHittable(author)
        assertAbsent(clear)
        assertHittable(migration)
        XCTAssertEqual(search.value as? String, "Migration")
    }

    func testAccountMenuProfileAndReplies() throws {
        launchApp(configuration: .init(authenticated: true))
        // First sync is quiet. The fixture delivers new replies on the next refresh.
        openAccountMenu()
        assertHittable(app.buttons["Replies"]).tap()
        let tabs = app.segmentedControls["profile.history"]
        XCTAssertTrue(assertHittable(tabs.buttons["Replies"]).isSelected)
        assertHittable(app.buttons["reply.101"])
        assertHittable(tabs.buttons["Posts"]).tap()
        assertHittable(app.buttons["profile.item.\(screenshotPostID)"])
        assertHittable(tabs.buttons["Comments"]).tap()
        let target = UITestFixtureReference.laterScreenshotCommentID
        assertHittable(app.buttons["profile.item.\(target)"])
        assertHittable(tabs.buttons["Replies"]).tap()
        assertHittable(app.buttons["reply.\(target)"])
        assertHittable(app.buttons["Close Profile"]).tap()
        let badge = app.buttons.matching(identifier: AccessibilityIdentifier.Feed.accountMenu)
        assertHittable(badge.matching(NSPredicate(format: "value CONTAINS '2'")).firstMatch)
        attachScreenshot("Feed with unread replies")
        openAccountMenu()
        let profile = assertHittable(app.buttons["View Profile"])
        XCTAssertTrue(profile.label.contains("ui-user"))
        XCTAssertTrue(assertHittable(app.buttons["Replies"]).label.contains("2"))
        attachScreenshot("Profile and Settings menu")
        profile.tap()
        XCTAssertTrue(assertHittable(tabs.buttons["Posts"]).isSelected)
        attachScreenshot("Account profile")
        assertHittable(app.buttons["Close Profile"]).tap()
        openSettings()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        openAccountMenu()
        assertHittable(app.buttons["Replies"]).tap()
        XCTAssertTrue(assertHittable(tabs.buttons["Replies"]).isSelected)
        let reply = assertHittable(app.buttons["reply.\(target)"])
        XCTAssertEqual(reply.value as? String, "Unread")
        attachScreenshot("Profile showing Replies")
        reply.tap()
        let highlighted = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(target)], in: commentsList
        )
        XCTAssertTrue(highlighted.isSelected)
        assertAbsent(tabs)
        attachScreenshot("Reply in context")
        if UIDevice.current.userInterfaceIdiom != .pad {
            edgeSwipeBack()
        }
        assertHittable(badge.matching(NSPredicate(format: "value CONTAINS '1'")).firstMatch)
        openAccountMenu()
        assertHittable(app.buttons["Replies"]).tap()
        assertHittable(app.buttons["Reply options"]).tap()
        assertHittable(app.buttons["Mark All as Read"]).tap()
        assertHittable(app.buttons["Close Profile"]).tap()
        XCTAssertFalse((assertHittable(accountMenu).value as? String)?.contains("1") == true)
        selectDestination("Bookmarks")
        assertHasVisibleIntersection(app.staticTexts["No bookmarks yet"], in: app)
        assertHittable(accountMenu)
        selectDestination("Search")
        assertHittable(app.searchFields.firstMatch)
        openSettings()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        assertHittable(app.searchFields.firstMatch)
        selectDestination("Feed")
        assertHittable(feedMenu("Top"))
    }

    func testFeedsAndTapToOpen() throws {
        launchApp()
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)

        // Category menu: Pool cursor pagination + Ask HN.
        assertHittable(feedMenu("Top")).tap()
        let pool = assertHittable(app.buttons["Pool"])
        XCTAssertLessThan(app.buttons["Active"].frame.midY, pool.frame.midY)
        XCTAssertLessThan(pool.frame.midY, app.buttons["Ask"].frame.midY)
        XCTAssertFalse(app.buttons[AccessibilityIdentifier.Feed.category("bookmarks")].exists)
        attachScreenshot("Feed menu with Pool")
        let top = app.buttons["Top"]
        XCTAssertTrue(top.isSelected || top.value as? String == "1", "Only the current feed should be checked")
        XCTAssertFalse(pool.isSelected || pool.value as? String == "1")
        pool.tap()
        assertHittable(feedMenu("Pool"))
        assertHasVisibleIntersection(feed.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)], in: feed)
        XCTAssertEqual(feed.buttons.matching(identifier: AccessibilityIdentifier.Feed.post(screenshotPostID)).count, 1)

        selectDestination("Bookmarks")
        assertHasVisibleIntersection(app.staticTexts["No bookmarks yet"], in: app)
        selectDestination("Feed")
        assertHittable(feedMenu("Pool")).tap()
        assertHittable(app.buttons["Top"]).tap()

        // Tap-to-Open Article vs comment count in standard & compact layouts + Ask HN text post.
        let title = feed.staticTexts["Swift 6.2 Released"]
        let count = feed.buttons["202 comments"]
        let form = app.collectionViews[AccessibilityIdentifier.Settings.form]
        let preference = app.buttons[AccessibilityIdentifier.Settings.tapToOpen]
        let compact = app.switches[AccessibilityIdentifier.Settings.compactFeed]
        let close = app.buttons[AccessibilityIdentifier.Settings.close]
        let sidebar = UIDevice.current.userInterfaceIdiom == .pad

        func checkDiscussion() {
            if sidebar {
                assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
            } else {
                assertFullyContained(expandedCommentsTitle, in: app, timeout: 8)
                edgeSwipeBack()
            }
        }

        func checkArticleAndCount() {
            let frame = assertHittable(title, timeout: 8).frame
            tapAbsolutePoint(x: frame.minX + frame.width / 3, y: frame.midY)
            assertFixtureArticleLoaded()
            if !sidebar { edgeSwipeBack() }
            assertHittable(count, timeout: 8).tap()
            checkDiscussion()
        }

        openSettings()
        assertHittable(close)
        scroll(form, untilVisible: preference, horizontalOffset: 0.08)
        assertHittable(preference).tap()
        assertHittable(app.buttons["Article"]).tap()
        assertHittable(close).tap()
        selectDestination("Feed")
        checkArticleAndCount()

        openSettings()
        assertHittable(close)
        scroll(form, untilVisible: compact, horizontalOffset: 0.08)
        assertHittable(compact).coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(compact.value as? String, "1")
        assertHittable(close).tap()
        selectDestination("Feed")
        checkArticleAndCount()

        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Ask"]).tap()
        let askRow = feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)]
        assertHittable(askRow).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"], in: commentsList
        )
        if !sidebar { edgeSwipeBack() }

        // Article preference routing also applies across Bookmarks, Search, and Profile,
        // while a bookmarked text post's thumbnail still opens its discussion.
        assertHittable(askRow).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()
        assertHittable(feedMenu("Ask")).tap()
        assertHittable(app.buttons["Top"]).tap()
        let story = feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHittable(story).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()
        selectDestination("Bookmarks")
        assertHasVisibleIntersection(app.navigationBars["Bookmarks"], in: app)
        attachScreenshot("Bookmarks with saved stories")
        assertHittable(story)
        assertHittable(askRow)
        assertHittable(app.staticTexts["Swift 6.2 Released"]).tap()
        assertFixtureArticleLoaded()
        if !sidebar { edgeSwipeBack() }
        askRow.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"], in: commentsList
        )
        if !sidebar { edgeSwipeBack() }

        selectDestination("Search")
        let field = assertHittable(app.searchFields.firstMatch)
        field.tap()
        field.typeText("Migration")
        let result = app.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)]
        assertHittable(result).press(forDuration: 0.8)
        assertHittable(app.buttons["View Profile"]).tap()
        assertHittable(app.buttons["profile.item.48400101"]).tap()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
        if !sidebar {
            edgeSwipeBack()
            assertHittable(app.buttons["profile.item.48400101"])
            edgeSwipeBack()
        }
        assertHittable(result).tap()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
    }

    func testReadPostsModesMigrationAndFullyReadFirstPage() throws {
        // 1. Default Dim, switch to Show, switch to Hide, keep newly read story in place,
        // and keep read posts visible and dimmed in Bookmarks, Search, and Profile.
        launchApp(configuration: UITestLaunchConfiguration(
            readPostIDs: [screenshotPostID],
            authenticated: true
        ))

        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)
        let readRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed
        )
        XCTAssertEqual(readRow.value as? String, "read, dimmed")

        // Bookmark the read story so we can verify Bookmarks keeps it visible and dimmed under Hide.
        assertHittable(readRow).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()

        func setReadPostsMode(_ option: String, captureMenu: Bool = false) {
            openSettings()
            let form = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
            let picker = app.buttons[AccessibilityIdentifier.Settings.readPostsDisplay]
            scroll(form, untilVisible: picker, horizontalOffset: 0.08)
            assertHittable(picker)
            XCTAssertTrue(
                picker.label.contains("Opened Posts"),
                "Expected Opened Posts row label, got: \(picker.label)"
            )
            picker.tap()
            if captureMenu {
                assertHittable(app.buttons["Hide on Refresh"])
                attachScreenshot("Opened Posts settings menu")
            }
            assertHittable(app.buttons[option]).tap()
            let selection = NSPredicate(format: "value == %@ OR label CONTAINS %@", option, option)
            let updated = app.buttons.matching(identifier: AccessibilityIdentifier.Settings.readPostsDisplay)
                .matching(selection).firstMatch
            XCTAssertTrue(updated.waitForExistence(timeout: 10), "Expected Opened Posts selection: \(option)")
            assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        }

        // Switch to Show Normally: read story stays visible and undimmed.
        setReadPostsMode("Show Normally")
        selectDestination("Feed")
        let undimmedRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed
        )
        XCTAssertEqual(undimmedRow.value as? String, "read")

        // Switch to Hide on Refresh: already-read story is hidden from Feed.
        setReadPostsMode("Hide on Refresh", captureMenu: true)
        selectDestination("Feed")
        assertAbsent(feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)

        // Opening an unread story marks it read but keeps it in place while reading.
        let unreadRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)],
            in: feed
        )
        XCTAssertEqual(unreadRow.value as? String, "unread")
        tapPost(unreadRow)
        let sidebar = UIDevice.current.userInterfaceIdiom == .pad
        if !sidebar {
            assertFullyContained(expandedCommentsTitle, in: app, timeout: 8)
            edgeSwipeBack()
        }
        let newlyReadRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(longCommentsPostID)],
            in: feed
        )
        XCTAssertEqual(newlyReadRow.value as? String, "read, dimmed")

        // Bookmarks keeps read posts visible and dimmed under Hide.
        selectDestination("Bookmarks")
        let bookmarkedRow = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: app
        )
        XCTAssertEqual(bookmarkedRow.value as? String, "read, dimmed")

        // Search keeps read posts visible and dimmed under Hide.
        selectDestination("Search")
        let searchField = assertHittable(app.searchFields.firstMatch)
        searchField.tap()
        searchField.typeText("Swift 6.2 Released")
        let searchResults = app.collectionViews[AccessibilityIdentifier.Feed.searchResults]
        let searchRow = assertHasVisibleIntersection(
            searchResults.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: searchResults
        )
        XCTAssertEqual(searchRow.value as? String, "read, dimmed")

        // Profile Posts keeps read posts visible and dimmed under Hide.
        openAccountMenu()
        assertHittable(app.buttons["View Profile"]).tap()
        let profileTabs = app.segmentedControls["profile.history"]
        assertHittable(profileTabs.buttons["Posts"]).tap()
        let profileRow = assertHasVisibleIntersection(
            app.buttons["profile.item.\(screenshotPostID)"],
            in: app
        )
        XCTAssertEqual(profileRow.value as? String, "read, dimmed")

        // 2. Migration from legacy Dim Read Posts preference (OFF -> Show, ON -> Dim).
        launchApp(configuration: UITestLaunchConfiguration(
            readPostIDs: [screenshotPostID],
            legacyDimReadPosts: false
        ))
        assertFullyContained(feed, in: app, timeout: 8)
        let migratedOffRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed
        )
        XCTAssertEqual(migratedOffRow.value as? String, "read")

        launchApp(configuration: UITestLaunchConfiguration(
            readPostIDs: [screenshotPostID],
            legacyDimReadPosts: true
        ))
        assertFullyContained(feed, in: app, timeout: 8)
        let migratedOnRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed
        )
        XCTAssertEqual(migratedOnRow.value as? String, "read, dimmed")

        // 3. Hide with the whole first page read via HACKERS_UI_READ_POST_IDS:
        // auto-advances Top to page 2, shows All Caught Up on Ask with Show Read Posts,
        // and advances Pool using its raw fetched cursor.
        let fullyReadIDs = Set(UITestFixtureReference.firstPagePostIDs + [UITestFixtureReference.askPostID])
        launchApp(configuration: UITestLaunchConfiguration(
            readPostIDs: fullyReadIDs,
            readPostsDisplay: .hide
        ))
        assertFullyContained(feed, in: app, timeout: 8)
        assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.secondPagePostID)],
            in: feed,
            timeout: 8
        )
        assertAbsent(feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)])

        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Ask"]).tap()
        assertHasVisibleIntersection(app.staticTexts["All caught up"], in: app, timeout: 8)
        assertHasVisibleIntersection(app.staticTexts["You’ve read all the stories loaded so far."], in: app)
        let showReadPostsButton = assertHittable(app.buttons[AccessibilityIdentifier.Feed.showReadPosts])
        attachScreenshot("All caught up empty state")
        showReadPostsButton.tap()

        let revealedAskRow = assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)],
            in: feed,
            timeout: 8
        )
        XCTAssertEqual(revealedAskRow.value as? String, "read, dimmed")
        assertAbsent(app.staticTexts["All caught up"])

        // Pool page 1 (screenshotPostID) is read; raw cursor advances to page 2 (searchOnlyPostID).
        assertHittable(feedMenu("Ask")).tap()
        assertHittable(app.buttons["Pool"]).tap()
        assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)],
            in: feed,
            timeout: 8
        )
        assertAbsent(feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)])
    }

    func testStoryFiltersPhraseDomainAndUndo() throws {
        launchApp()
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)

        let airlinePostID = 48_345_248
        let airlineRow = feed.buttons[AccessibilityIdentifier.Feed.post(airlinePostID)]
        let swiftRow = feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        let jobRow = feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.jobPostID)]
        assertHasVisibleIntersection(airlineRow, in: feed)
        assertHasVisibleIntersection(swiftRow, in: feed)

        // 1. Context menu hides stories from simpleflying.com and Undo restores them.
        assertHittable(airlineRow).press(forDuration: 0.8)
        let hideDomainAction = assertHittable(app.buttons["Hide Stories from simpleflying.com"])
        attachScreenshot("Story context menu hide domain")
        hideDomainAction.tap()

        // Check the state while Undo is available without waiting out the five-second toast.
        let undoButton = assertHittable(app.buttons[AccessibilityIdentifier.Toast.action])
        XCTAssertFalse(airlineRow.exists)
        XCTAssertTrue(hasVisibleIntersection(app.staticTexts["Hid stories from simpleflying.com"], in: app))
        attachScreenshot("Hide domain undo toast")
        undoButton.tap()
        assertHasVisibleIntersection(airlineRow, in: feed, timeout: 8)
        assertAbsent(undoButton)

        // 2. Filters belongs below the last category, outside the navigation bar.
        let filters = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Filters'")).firstMatch
        XCTAssertFalse(filters.exists)
        attachScreenshot("Feed before opening menu")
        assertHittable(feedMenu("Top")).tap()
        let jobs = assertHittable(app.buttons["Jobs"])
        XCTAssertGreaterThan(assertHittable(filters).frame.minY, jobs.frame.maxY)
        attachScreenshot("Feed menu with Filters")
        jobs.tap()
        assertHasVisibleIntersection(jobRow, in: feed, timeout: 8)

        // 3. The feed menu and Settings must edit the same rules.
        assertHittable(feedMenu("Jobs")).tap()
        assertHittable(filters).tap()
        let filtersList = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Filters.list], in: app)
        addFilter(
            in: filtersList,
            buttonID: AccessibilityIdentifier.Filters.addPhrase,
            alertTitle: "Add Word or Phrase",
            fieldPlaceholder: "Word or phrase",
            input: "is hiring",
            expectedRowID: AccessibilityIdentifier.Filters.phrase("is hiring")
        )
        addFilter(
            in: filtersList,
            buttonID: AccessibilityIdentifier.Filters.addDomain,
            alertTitle: "Add Domain",
            fieldPlaceholder: "example.com",
            input: "https://www.simpleflying.com/united-airlines/",
            expectedRowID: AccessibilityIdentifier.Filters.domain("simpleflying.com")
        )
        attachScreenshot("Filters screen")
        assertHittable(app.buttons["Done"]).tap()

        // 4. Jobs & Top hide matching stories while Search remains unaffected.
        selectDestination("Feed")
        assertAbsent(jobRow)
        assertHasVisibleIntersection(app.staticTexts["No Stories to Show"], in: app, timeout: 8)

        assertHittable(app.buttons[AccessibilityIdentifier.Feed.manageFilters]).tap()
        assertFullyContained(filtersList, in: app)
        assertHittable(app.buttons["Done"]).tap()
        assertHittable(feedMenu("Jobs")).tap()
        XCTAssertTrue(assertHittable(filters).label.contains("2"))
        attachScreenshot("Feed menu with two active filters")
        assertHittable(app.buttons["Top"]).tap()
        assertHasVisibleIntersection(swiftRow, in: feed, timeout: 8)
        assertAbsent(airlineRow)

        selectDestination("Search")
        let searchField = assertHittable(app.searchFields.firstMatch)
        searchField.tap()
        searchField.typeText("United Airlines\n")
        let searchResults = app.collectionViews[AccessibilityIdentifier.Feed.searchResults]
        assertHasVisibleIntersection(
            searchResults.buttons[AccessibilityIdentifier.Feed.post(airlinePostID)],
            in: searchResults,
            timeout: 8
        )

        // 5. Remove both filters and verify the hidden stories return.
        let reopenList = openFiltersSettings()
        deleteFilter(rowID: AccessibilityIdentifier.Filters.phrase("is hiring"), in: reopenList)
        deleteFilter(rowID: AccessibilityIdentifier.Filters.domain("simpleflying.com"), in: reopenList)
        closeFiltersSettings()

        selectDestination("Feed")
        assertHasVisibleIntersection(airlineRow, in: feed, timeout: 8)

        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Jobs"]).tap()
        assertHasVisibleIntersection(jobRow, in: feed, timeout: 8)
    }

    private func openFiltersSettings() -> XCUIElement {
        openSettings()
        let settingsForm = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
        let filtersRow = app.buttons[AccessibilityIdentifier.Settings.filters]
        scroll(settingsForm, untilVisible: filtersRow, horizontalOffset: 0.08)
        assertHittable(filtersRow).tap()
        let list = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Filters.list], in: app)
        assertHasVisibleIntersection(app.staticTexts["Words and Phrases"], in: list)
        assertHasVisibleIntersection(app.staticTexts["Domains"], in: list)
        return list
    }

    private func addFilter(
        in list: XCUIElement,
        buttonID: String,
        alertTitle: String,
        fieldPlaceholder: String,
        input: String,
        expectedRowID: String
    ) {
        assertHittable(app.buttons[buttonID]).tap()
        let alert = app.alerts[alertTitle]
        assertHittable(alert.textFields[fieldPlaceholder]).typeText(input)
        let addButton = alert.buttons["Add"]
        XCTAssertTrue(addButton.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertNotNil(waitForStableFrame(of: addButton, timeout: 5) { _ in true })
        assertHittable(addButton).tap()
        assertHasVisibleIntersection(list.staticTexts[expectedRowID], in: list)
    }

    private func deleteFilter(rowID: String, in list: XCUIElement) {
        let cell = assertHasVisibleIntersection(list.staticTexts[rowID], in: list)
        cell.swipeLeft()
        assertHittable(app.buttons["Delete"]).tap()
        assertAbsent(cell)
    }

    private func closeFiltersSettings() {
        let backButton = app.navigationBars.buttons.matching(
            NSPredicate(format: "identifier == 'BackButton' OR label == 'Back' OR label == 'Settings'")
        ).firstMatch
        assertHittable(backButton).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
    }

    func testBrowsingHistoryOrderPersistenceAndClear() throws {
        let historyStorage = UUID()
        let firstStoryID = screenshotPostID
        let secondStoryID = longCommentsPostID
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let configuration = UITestLaunchConfiguration(browserMode: .customBrowser)

        launchApp(configuration: configuration, historyStorage: historyStorage)
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)

        for storyID in [firstStoryID, secondStoryID] {
            let row = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(storyID)], timeout: 8)
            tapPost(row)
            if pad {
                assertHasVisibleIntersection(commentsList, in: app, timeout: 8)
            } else {
                assertFullyContained(browserView, in: app, timeout: 8)
                edgeSwipeBack()
                assertHittable(feedMenu("Top"))
            }
        }

        selectDestination("History")
        let historyList = app.collectionViews[AccessibilityIdentifier.Feed.historyList]
        assertFullyContained(historyList, in: app, timeout: 8)
        assertHasVisibleIntersection(app.staticTexts["Today"], in: app)
        let firstRow = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(firstStoryID)])
        let secondRow = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(secondStoryID)])
        XCTAssertLessThan(secondRow.frame.minY, firstRow.frame.minY)
        attachScreenshot("Browsing history after opening two stories")

        app.terminate()
        launchApp(configuration: configuration, historyStorage: historyStorage)
        selectDestination("History")
        let relaunchedList = app.collectionViews[AccessibilityIdentifier.Feed.historyList]
        assertFullyContained(relaunchedList, in: app, timeout: 8)
        let relaunchedFirst = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(firstStoryID)])
        let relaunchedSecond = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(secondStoryID)])
        XCTAssertLessThan(relaunchedSecond.frame.minY, relaunchedFirst.frame.minY)
        attachScreenshot("Browsing history after relaunch")

        // The thumbnail opens the article, while the row opens comments.
        let secondFrame = relaunchedSecond.frame
        tapAbsolutePoint(x: secondFrame.minX + secondFrame.width * 0.08, y: secondFrame.midY)
        if pad {
            assertHasVisibleIntersection(browserView, in: app, timeout: 8)
        } else {
            assertHasVisibleIntersection(browserView, in: app, timeout: 8)
            assertFixtureArticleLoaded()
            assertAbsent(expandedCommentsTitle, timeout: 2)
            edgeSwipeBack()
            assertFullyContained(relaunchedList, in: app, timeout: 8)
        }

        let rowToOpen = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(firstStoryID)])
        tapPost(rowToOpen)
        if pad {
            assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList, timeout: 8)
        } else {
            assertFullyContained(browserView, in: app, timeout: 8)
            assertHasVisibleIntersection(expandedCommentsTitle, in: app, timeout: 8)
            edgeSwipeBack()
            assertFullyContained(relaunchedList, in: app, timeout: 8)
        }
        XCTAssertTrue(
            waitForHistoryOrder(upperID: firstStoryID, lowerID: secondStoryID),
            "Reopening a story should move it to the top of History"
        )
        attachScreenshot("Browsing history after reopening a story")

        let rowToRemove = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(secondStoryID)])
        rowToRemove.swipeLeft()
        let remove = assertHittable(app.buttons["Delete"], timeout: 8)
        remove.tap()
        XCTAssertTrue(rowToRemove.waitForNonExistence(timeout: 8))
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(firstStoryID)])
        attachScreenshot("Browsing history after swipe removal")

        openSettings()
        let form = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
        let clearHistory = app.buttons[AccessibilityIdentifier.Settings.clearHistory]
        scroll(form, untilVisible: clearHistory, horizontalOffset: 0.08)
        assertHittable(clearHistory).tap()
        let alert = app.alerts["Clear History?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        assertHittable(alert.buttons["Clear"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()

        selectDestination("History")
        assertHasVisibleIntersection(app.staticTexts["No history yet"], in: app, timeout: 8)
        attachScreenshot("Browsing history cleared")
    }

    private func waitForHistoryOrder(
        upperID: Int,
        lowerID: Int,
        timeout: TimeInterval = 8
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let upper = app.buttons[AccessibilityIdentifier.Feed.post(upperID)]
            let lower = app.buttons[AccessibilityIdentifier.Feed.post(lowerID)]
            if upper.exists, lower.exists {
                let upperFrame = upper.frame
                let lowerFrame = lower.frame
                if !upperFrame.isEmpty, !lowerFrame.isEmpty, upperFrame.minY < lowerFrame.minY {
                    return true
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    func testBestRangesAndPagination() throws {
        launchApp()
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)

        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Best"]).tap()
        assertHittable(feedMenu("Best"))
        assertHasVisibleIntersection(app.staticTexts["Last 2 days"], in: app)
        assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed
        )

        assertHittable(feedMenu("Best")).tap()
        assertHittable(rangeMenu).tap()
        let dayOption = assertHittable(app.buttons[AccessibilityIdentifier.Feed.bestRange("day")])
        let twoDaysOption = assertHittable(app.buttons[AccessibilityIdentifier.Feed.bestRange("default")])
        let weekOption = assertHittable(app.buttons[AccessibilityIdentifier.Feed.bestRange("week")])
        XCTAssertEqual(dayOption.label, "Last day")
        XCTAssertEqual(twoDaysOption.label, "Last 2 days")
        XCTAssertEqual(weekOption.label, "Last week")
        XCTAssertLessThan(dayOption.frame.midY, twoDaysOption.frame.midY)
        XCTAssertLessThan(twoDaysOption.frame.midY, weekOption.frame.midY)
        twoDaysOption.tap()

        let ranges: [(identifier: String, label: String, first: Int, secondPage: Int)] = [
            ("day", "Last day", UITestFixtureReference.bestDayFirstPostID, UITestFixtureReference.bestDaySecondPagePostID),
            ("week", "Last week", UITestFixtureReference.bestWeekFirstPostID, UITestFixtureReference.bestWeekSecondPagePostID),
            ("month", "Last month", UITestFixtureReference.bestMonthFirstPostID, UITestFixtureReference.bestMonthSecondPagePostID),
            ("year", "Last year", UITestFixtureReference.bestYearFirstPostID, UITestFixtureReference.bestYearSecondPagePostID)
        ]
        for range in ranges {
            selectBestRange(range.identifier, label: range.label)
            assertHittable(feedMenu("Best"))
            assertHasVisibleIntersection(app.staticTexts[range.label], in: app)
            assertHasVisibleIntersection(
                feed.buttons[AccessibilityIdentifier.Feed.post(range.first)],
                in: feed,
                timeout: 8
            )
            let secondPage = feed.buttons[AccessibilityIdentifier.Feed.post(range.secondPage)]
            scroll(feed, untilVisible: secondPage, maxDrags: 10)
            assertHasVisibleIntersection(secondPage, in: feed, timeout: 8)
            attachScreenshot("Best \(range.label) second page")
        }

        assertHittable(feedMenu("Best")).tap()
        assertHittable(app.buttons["Top"]).tap()
        assertAbsent(app.staticTexts["Last year"])
        assertHittable(feedMenu("Top")).tap()
        XCTAssertFalse(rangeMenu.exists)
        assertHittable(app.buttons["Best"]).tap()
        assertHittable(feedMenu("Best"))
        assertHasVisibleIntersection(app.staticTexts["Last 2 days"], in: app)
        assertHasVisibleIntersection(
            feed.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)],
            in: feed,
            timeout: 8
        )
    }

    func testBestMonthUpvoteResolvesVoteLinks() throws {
        launchApp(configuration: .init(authenticated: true))
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertFullyContained(feed, in: app, timeout: 8)
        assertHittable(feedMenu("Top")).tap()
        assertHittable(app.buttons["Best"]).tap()
        selectBestRange("month", label: "Last month")

        let monthPost = feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.bestMonthFirstPostID)]
        assertHasVisibleIntersection(monthPost, in: feed, timeout: 8)
        let upvote = assertHittable(
            app.buttons["\(UITestFixtureReference.bestMonthUpvoteScore) points"],
            timeout: 8
        )
        upvote.tap()

        let upvoted = app.buttons["\(UITestFixtureReference.bestMonthUpvoteScore + 1) points, upvoted"]
        XCTAssertTrue(
            upvoted.waitForExistence(timeout: 10),
            "Upvoting an Algolia story should resolve its vote links on demand"
        )
        attachScreenshot("Best Month upvoted")
    }

    private var rangeMenu: XCUIElement {
        // UIKit can expose a title submenu by its visible label alone.
        app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == 'Range'", AccessibilityIdentifier.Feed.bestRangeMenu
        )).firstMatch
    }

    private func selectBestRange(_ identifier: String, label: String) {
        assertHittable(feedMenu("Best")).tap()
        assertHittable(rangeMenu).tap()
        let option = app.buttons.matching(
            NSPredicate(
                format: "identifier == %@ OR label == %@",
                AccessibilityIdentifier.Feed.bestRange(identifier),
                label
            )
        ).firstMatch
        assertHittable(option, timeout: 5).tap()
    }
}

extension HackersUITestCase {
    var accountMenu: XCUIElement { app.buttons[AccessibilityIdentifier.Feed.accountMenu] }

    func openAccountMenu() {
        assertHittable(accountMenu).tap()
    }

    func openSettings() {
        openAccountMenu()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton]).tap()
    }

    // Safari runs outside the app and cannot use its in-process WebKit fixtures.
    func launchSafariArticle(route: UITestLaunchConfiguration.Route = .feed, longThread: Bool = false, reader: Bool = false) throws {
        try launchServedArticle(
            configuration: UITestLaunchConfiguration(browserMode: .inAppBrowser, route: route, safariReaderMode: reader),
            longThread: longThread
        )
    }

    func startLoopbackArticleServer(
        title: String,
        body: String,
        onSent: @escaping @Sendable () -> Void
    ) throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        let ready = expectation(description: "Loopback server ready for \(title)")
        server.stateUpdateHandler = { state in
            if case .ready = state { ready.fulfill() }
        }
        let paragraph = "<p>\(body). Additional fixture content ensures Safari Reader renders the article cleanly.</p>"
        let html = """
        <!doctype html><html lang="en"><head><title>\(title)</title>
        <meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body><article><h1>\(title)</h1>\(String(repeating: paragraph, count: 12))</article></body></html>
        """
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\n"
        let response = Data((headers + "Cache-Control: no-store\r\nConnection: close\r\n\r\n" + html).utf8)
        server.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, _, error in
                guard let data, error == nil else { return connection.cancel() }
                let isArticle = data.starts(with: "GET /article ".utf8)
                connection.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
                    if error == nil, isArticle {
                        onSent()
                    }
                })
            }
        }
        server.start(queue: .global())
        wait(for: [ready], timeout: 5)
        addTeardownBlock { server.cancel() }
        return try XCTUnwrap(server.port).rawValue
    }

    /// Serves linked pages over loopback, because in-process HTML fixtures have no page history.
    /// Each has its own background color so a screenshot shows which one is visible.
    func launchServedArticle(configuration: UITestLaunchConfiguration, longThread: Bool = false) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        let ready = expectation(description: "Safari fixture listening on loopback")
        server.stateUpdateHandler = { state in
            if case .ready = state { ready.fulfill() }
        }
        let paragraph = "<p>Swift brings improvements to concurrency, performance and everyday programming.</p>"
        let html = """
        <!doctype html><html lang="en"><head><title>Swift 6.2 Released</title>
        <meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body style="background:#fc0"><nav><button>Fixture site menu</button></nav><article><h1>Swift 6.2 Released</h1>
        <p><a href="/linked">Open linked page</a></p>
        \(String(repeating: paragraph, count: 20))</article></body></html>
        """
        let linkedHTML = """
        <!doctype html><html lang="en"><head><title>Linked page</title>
        <meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body style="background:#0cf"><h1>Linked page content</h1><p><a href="javascript:history.back()">Return to article</a></p>
        \(String(repeating: paragraph, count: 20))</body></html>
        """
        let responses = [html, linkedHTML].map { page in
            let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\n"
            return Data((headers + "Cache-Control: no-store\r\nConnection: close\r\n\r\n" + page).utf8)
        }
        server.newConnectionHandler = { [safariArticleSent] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: "GET /article ".utf8.count, maximumLength: 16384) { data, _, _, error in
                guard let data, error == nil else { return connection.cancel() }
                let isArticle = data.starts(with: "GET /article ".utf8)
                let response = responses[data.starts(with: "GET /linked ".utf8) ? 1 : 0]
                connection.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
                    if let error {
                        print("Safari fixture send failed: \(error)")
                    } else if isArticle {
                        print("Safari fixture sent article")
                        safariArticleSent.signal()
                    }
                })
            }
        }
        server.start(queue: .global())
        wait(for: [ready], timeout: 5)
        addTeardownBlock { server.cancel() }
        let port = try XCTUnwrap(server.port)
        launchApp(configuration: configuration, safariPort: port.rawValue, longThread: longThread)
    }

    func dismissSafariArticle(reader: Bool = false, afterLoading: () -> Void = {}) throws {
        let close = app.buttons.matching(NSPredicate(
            format: "identifier == 'CancelBarItemButton' OR label == 'Done' OR label == 'Close'"
        )).firstMatch
        guard close.waitForExistence(timeout: 60) else {
            attachScreenshot("Safari close control missing")
            XCTFail("Safari did not present a close control")
            return
        }
        guard safariArticleSent.wait(timeout: .now() + 45) == .success else {
            attachScreenshot("Safari fixture response missing")
            XCTFail("The loopback server did not finish sending the article")
            return
        }
        let article = app.webViews.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Swift brings improvements to concurrency")
        ).firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 45), "Safari did not display the article after the fixture sent it")
        let navigation = app.webViews.buttons["Fixture site menu"]
        if reader {
            XCTAssertTrue(navigation.waitForNonExistence(timeout: 30))
        } else {
            XCTAssertTrue(navigation.waitForExistence(timeout: 45))
        }
        assertHasVisibleIntersection(article, in: app)
        afterLoading()
        // The Duo application frame can still describe its inactive outer screen.
        let windows = app.windows.allElementsBoundByIndex.map(\.frame)
        _ = try XCTUnwrap(waitForStableFrame(of: close, timeout: 20) { frame in
            windows.contains { isMeaningfullyVisible(frame, in: $0) }
        }, "Expected Safari's close control to be visible")
        assertAbsent(app.webViews[AccessibilityIdentifier.Browser.fixtureArticle], timeout: 1)
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertAbsent(close, timeout: 8)
    }
}
