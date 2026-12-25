import Domain
import Network
import Shared
import XCTest

@MainActor
final class FeedAndSettingsUITests: HackersUITestCase {
    func testPublicProfiles() throws {
        launchApp(configuration: .init(authenticated: true))
        let ownProfile = assertHittable(app.buttons["My Profile"], timeout: 8)
        attachScreenshot("Feed with profile")
        ownProfile.tap()
        assertHittable(app.buttons["profile.item.48350598"])
        XCTAssertTrue(app.staticTexts["ui-user"].waitForExistence(timeout: 5))
        assertHittable(app.buttons["profile.item.48345840"])
        attachScreenshot("Own posts")
        app.swipeDown()
        assertHittable(app.buttons["Sort posts"]).tap()
        assertHittable(app.buttons["Popular"]).tap()
        assertHittable(app.buttons["profile.item.48345840"])
        waitForNonExistence(app.buttons["profile.item.48350598"], timeout: 5)
        assertHittable(app.buttons["Sort posts"]).tap()
        assertHittable(app.buttons["Newest"]).tap()
        assertHittable(app.buttons["profile.item.48350598"])
        let history = app.segmentedControls["profile.history"]
        assertHittable(history.buttons["Comments"]).tap()
        assertHittable(app.buttons["profile.item.48354415"])
        attachScreenshot("Comment history")
        assertHittable(app.buttons["profile.story.48354415"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)])
        edgeSwipeBack()
        assertHittable(app.buttons["profile.item.48354415"]).tap()
        let comment = app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.laterScreenshotCommentID)]
        assertHittable(comment).press(forDuration: 1)
        assertHittable(app.buttons["View Profile"])
        attachScreenshot("Comment menu")
        app.buttons["View Profile"].tap()
        assertHittable(app.buttons["profile.item.48350598"])
        XCTAssertTrue(app.staticTexts["kerneltoast"].waitForExistence(timeout: 5))
        attachScreenshot("Comment author")
        edgeSwipeBack()
        assertHittable(comment)
        edgeSwipeBack()
        assertHittable(history.buttons["Posts"]).tap()
        assertHittable(app.buttons["profile.item.48345840"]).tap()
        assertFullyContained(commentsList, in: app)
        assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstLongCommentID)],
            in: commentsList
        )

        launchApp()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        XCTAssertFalse(app.buttons["My Profile"].exists)
        XCTAssertFalse(app.buttons["swiftlang"].exists)
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]).press(forDuration: 1)
        assertHittable(app.buttons["View Profile"])
        attachScreenshot("Feed menu")
        app.buttons["View Profile"].tap()
        XCTAssertTrue(app.staticTexts["swiftlang"].waitForExistence(timeout: 5))
        assertHittable(app.buttons["profile.item.48350598"])
    }

    func testRepliesInbox() throws {
        launchApp(configuration: .init(authenticated: true))
        let profile = app.buttons["My Profile"]
        assertHittable(profile, timeout: 8).tap()
        let tabs = app.segmentedControls["profile.history"]
        assertHittable(tabs.buttons["Replies"]).tap()
        let direct = app.buttons["reply.48354415"]
        assertHittable(app.buttons["reply.106"])
        assertHittable(app.buttons["reply.48354262"])
        assertHittable(app.buttons["reply.101"])
        XCTAssertFalse(app.buttons["reply.102"].exists)
        XCTAssertFalse(app.buttons["reply.103"].exists)
        attachScreenshot("Inbox")
        assertHittable(app.buttons["Reply options"]).tap()
        assertHittable(app.buttons["Unread Only"])
        XCTAssertFalse(app.buttons["Reply Notifications"].exists)
        attachScreenshot("Reply options")
        app.buttons["Unread Only"].tap()
        XCTAssertTrue(app.staticTexts["No unread replies."].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)))
        assertHittable(app.buttons["reply.104"], timeout: 8)
        attachScreenshot("Unread inbox")
        edgeSwipeBack()
        assertHittable(profile)
        XCTAssertEqual(profile.value as? String, "2 unread replies")
        attachScreenshot("Reply badge")
        profile.tap()
        assertHittable(app.buttons["reply.104"])
        XCTAssertTrue(tabs.buttons["Replies"].isSelected)
        assertHittable(app.buttons["reply.author.104"]).tap()
        XCTAssertTrue(app.staticTexts["newcomer"].waitForExistence(timeout: 5))
        XCTAssertFalse(tabs.buttons["Replies"].exists)
        edgeSwipeBack()
        XCTAssertEqual(assertHittable(direct).value as? String, "Unread")
        direct.tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.laterScreenshotCommentID)])
        edgeSwipeBack()
        XCTAssertNotEqual(assertHittable(direct).value as? String, "Unread")
        XCTAssertEqual(assertHittable(app.buttons["reply.104"]).value as? String, "Unread")
        edgeSwipeBack()
        XCTAssertEqual(assertHittable(profile).value as? String, "1 unread reply")
        attachScreenshot("One unread reply")
        profile.tap()
        assertHittable(app.buttons["Reply options"]).tap()
        assertHittable(app.buttons["Mark All as Read"]).tap()
        XCTAssertNotEqual(assertHittable(app.buttons["reply.104"]).value as? String, "Unread")
        assertHittable(tabs.buttons["Posts"]).tap()
        assertHittable(app.buttons["profile.item.48350598"]).press(forDuration: 1)
        assertHittable(app.buttons["Muted"]).tap()
        assertHittable(tabs.buttons["Replies"]).tap()
        assertHittable(direct)
        XCTAssertFalse(app.buttons["reply.48354262"].exists)
        assertHittable(tabs.buttons["Posts"]).tap()
        assertHittable(app.buttons["profile.item.48350598"]).press(forDuration: 1)
        assertHittable(app.buttons["All Comments"]).tap()
        assertHittable(tabs.buttons["Replies"]).tap()
        assertHittable(app.buttons["reply.102"])
        edgeSwipeBack()
        XCTAssertTrue((assertHittable(profile).value as? String ?? "").isEmpty)
        attachScreenshot("Cleared reply badge")
    }

    func testReplyRefreshesCachedThread() throws {
        launchApp(
            configuration: .init(authenticated: true),
            delayedReplyID: UITestFixtureReference.laterScreenshotCommentID
        )
        let story = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        tapPost(story)
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)], timeout: 8)
        XCTAssertFalse(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.laterScreenshotCommentID)].exists
        )
        edgeSwipeBack()

        let profile = assertHittable(app.buttons["My Profile"], timeout: 8)
        profile.tap()
        let tabs = app.segmentedControls["profile.history"]
        assertHittable(tabs.buttons["Replies"]).tap()
        assertHittable(app.buttons["reply.106"], timeout: 8)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)))
        let direct = assertHittable(app.buttons["reply.48354415"], timeout: 8)
        direct.tap()

        assertHittable(
            app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.laterScreenshotCommentID)],
            timeout: 8
        )
        attachScreenshot("Refreshed cached thread reply")
    }

    func testProfileVotesAndBookmarks() throws {
        launchApp(configuration: .init(route: .comments(postID: screenshotPostID), authenticated: true))
        let title = assertHittable(commentsList.staticTexts["Swift 6.2 Released"], timeout: 8)
        XCTAssertFalse(commentsList.buttons["swiftlang"].exists)
        attachScreenshot("Discussion header")
        title.press(forDuration: 1)
        assertHittable(app.buttons["View Profile"]).tap()
        assertHittable(app.buttons["profile.item.48400101"])
        assertHittable(app.buttons["188 points"]).tap()
        assertHittable(app.buttons["189 points, upvoted"])
        assertHittable(app.buttons["Save for later"].firstMatch).tap()
        assertHittable(app.buttons["Remove bookmark"])
        attachScreenshot("Profile actions")
        let history = app.segmentedControls["profile.history"]
        assertHittable(history.buttons["Comments"]).tap()
        assertHittable(history.buttons["Posts"]).tap()
        app.swipeDown()
        assertHittable(app.buttons["189 points, upvoted"]).tap()
        assertHittable(app.buttons["188 points"])
        assertHittable(app.buttons["Remove bookmark"]).tap()
        waitForNonExistence(app.buttons["Remove bookmark"], timeout: 3)
    }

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
        attachScreenshot("Standard post ages")

        let settingsButton = assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton])
        settingsButton.tap()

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
        assertHittable(app.buttons["Close"]).tap()
        assertHittable(settingsButton)
        assertHasVisibleIntersection(age, in: feed)
        XCTAssertLessThan(age.frame.maxY, app.staticTexts["Swift 6.2 Released"].frame.minY)
        XCTAssertFalse(feed.buttons["swiftlang"].exists)
        attachScreenshot("Compact post ages")
        // A squeezed count wraps, leaving its button no wider than a shorter count's.
        let shortCount = assertHittable(feed.buttons["202 comments"]).frame
        let longCount = assertHittable(feed.buttons["1,075 comments"]).frame
        XCTAssertGreaterThan(longCount.width, shortCount.width + 1)
    }

    func testWhatsNewFromSettings() throws {
        launchApp()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton], timeout: 8).tap()
        assertHittable(app.buttons["Show What's New"]).tap()
        let scrollView = app.scrollViews.firstMatch
        assertHasVisibleIntersection(app.staticTexts["Public profiles"], in: scrollView)
        attachScreenshot("Whats New 5.7")
        let gestures = app.staticTexts["Browser gestures"]
        scroll(scrollView, untilVisible: gestures)
        assertHasVisibleIntersection(gestures, in: scrollView)
        let last = app.staticTexts["Reading discussions"]
        scroll(scrollView, untilVisible: last)
        assertHasVisibleIntersection(last, in: scrollView)
        attachScreenshot("Whats New discussions")
        assertHittable(app.buttons["Continue"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton])
    }

    func testSmokeOpenCustomBrowserFromFeed() throws {
        launchApp(linkBrowserMode: .customBrowser)

        let post = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)], timeout: 8)
        tapPost(post)

        assertFullyContained(browserView, in: app)
        assertFullyContained(expandedCommentsTitle, in: app)

        // The expanded comments cover the article. Check the real page once
        // it is revealed, rather than requiring hidden WebKit content in AX.
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded()
        let article = app.webViews[AccessibilityIdentifier.Browser.fixtureArticle]
        assertHasVisibleIntersection(
            article.staticTexts["A focused read with the story, context, and conversation kept in one place."],
            in: article
        )
    }

    func testWidgetOpensInSelectedBrowser() throws {
        launchApp(linkBrowserMode: .customBrowser)
        let route = "com.weiranzhang.Hackers://widget?id=\(screenshotPostID)"
        app.open(try XCTUnwrap(URL(string: route + "&source=news&open=discussion")))
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)])
        attachScreenshot("Widget discussion")
        assertFullyContained(browserView, in: app)
        assertFullyContained(expandedCommentsTitle, in: app)
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded()

        app.open(try XCTUnwrap(URL(string: route + "&source=bookmarks&open=article")))
        assertFixtureArticleLoaded()
        assertHasVisibleIntersection(collapsedCommentsHeader, in: app)
        attachScreenshot("Widget article")

        let ask = "com.weiranzhang.Hackers://widget?id=\(UITestFixtureReference.askPostID)"
        app.open(try XCTUnwrap(URL(string: ask + "&source=ask&open=article")))
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList
        )
        XCTAssertFalse(browserView.exists)
        attachScreenshot("Widget text post")

        launchApp(linkBrowserMode: .inAppBrowser)
        app.open(try XCTUnwrap(URL(string: route + "&source=news&open=discussion")))
        assertHittable(app.buttons[AccessibilityIdentifier.Comments.comment(UITestFixtureReference.firstScreenshotCommentID)])
        XCTAssertFalse(browserView.exists)
        attachScreenshot("Widget standalone discussion")
    }

    func testWidgetReplacesOpenInAppBrowser() throws {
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
        launchApp(
            configuration: UITestLaunchConfiguration(browserMode: .inAppBrowser),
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

        // Use the system URL opener so iOS delivers each widget link to the running app
        // rather than relaunching it.
        XCUIDevice.shared.system.open(firstArticleRoute)
        XCTAssertTrue(close.waitForExistence(timeout: 60))
        XCTAssertEqual(firstSent.wait(timeout: .now() + 45), .success)
        let firstText = app.webViews.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "First Safari article content")
        ).firstMatch
        XCTAssertTrue(firstText.waitForExistence(timeout: 45))

        // Tapping a discussion widget while In-App Browser is open must dismiss Safari.
        XCUIDevice.shared.system.open(askDiscussionRoute)
        assertAbsent(close, timeout: 10)
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList,
            timeout: 10
        )
        attachScreenshot("Widget discussion dismissed Safari")

        // Open an article in Safari again, then tap another article widget.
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
        attachScreenshot("Widget article replaced Safari")

        // Closing the new Safari must return directly to the app, not a stacked old Safari.
        let viewport = app.frame
        let frame = try XCTUnwrap(waitForStableFrame(of: close, timeout: 20) {
            isMeaningfullyVisible($0, in: viewport)
        })
        tapAbsolutePoint(x: frame.midX, y: frame.midY)
        assertAbsent(close, timeout: 8)
    }

    func testReaderOptionFollowsBrowserModeWithoutResettingPreference() throws {
        launchApp(linkBrowserMode: .inAppBrowser)

        let (settings, picker) = openBrowserSettings()
        let reader = app.switches[AccessibilityIdentifier.Settings.safariReaderMode]
        scroll(settings, untilVisible: reader)
        try enableReader(reader)
        attachScreenshot("In-App Browser with Reader enabled")

        for mode in ["Embedded Browser", "System Browser"] {
            try selectBrowserMode(mode, using: picker)
            let nextRow = app.switches[AccessibilityIdentifier.Settings.dimReadPosts]
            scroll(settings, untilVisible: nextRow)
            assertHittable(nextRow)
            attachScreenshot(mode)
            assertAbsent(reader)
        }

        try selectBrowserMode("In-App Browser", using: picker)
        scroll(settings, untilVisible: reader)
        XCTAssertEqual(assertHittable(reader).value as? String, "1")
    }

    func testReaderArticlesUseSafariAndReturnToTheirOrigin() throws {
        try launchSafariArticle(reader: true)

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
        assertHittable(app.navigationBars.buttons["Top"]).tap()
        assertHittable(app.buttons["Ask"]).tap()
        let askRow = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)])
        askRow.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList
        )
    }

    private func openBrowserSettings() -> (XCUIElement, XCUIElement) {
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton]).tap()
        let settings = assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
        let picker = app.buttons[AccessibilityIdentifier.Settings.linkBrowserMode]
        // Start beside the text-size slider on shorter screens.
        scroll(settings, untilVisible: picker, horizontalOffset: 0.08)
        return (settings, picker)
    }

    private func enableReader(_ reader: XCUIElement) throws {
        let toggle = assertHittable(reader)
        XCTAssertEqual(toggle.value as? String, "0")
        // The Form may expose the entire row. Hold the thumb briefly so a slow
        // simulator observes both touch phases, then require a real state change.
        let frame = try XCTUnwrap(waitForStableFrame(of: toggle, timeout: 8) {
            self.app.frame.contains($0)
        })
        let x = frame.width > 100 ? 1 - 42 / frame.width : 0.5
        toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).press(forDuration: 0.2)
        // Resolve the identifier and value in one accessibility snapshot.
        let enabled = app.switches.matching(identifier: AccessibilityIdentifier.Settings.safariReaderMode)
            .matching(NSPredicate(format: "value == '1'")).firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 20), "Reader should be enabled after one press")
    }

    private func selectBrowserMode(_ mode: String, using picker: XCUIElement) throws {
        // Removing the Reader row relayouts the Form. Use its settled picker
        // frame and verify the selection after one interaction.
        let viewport = app.frame
        _ = try XCTUnwrap(waitForStableFrame(of: picker, timeout: 10) { viewport.contains($0) })
        picker.press(forDuration: 0.2)
        assertHittable(app.buttons[mode]).tap()
        let selection = NSPredicate(format: "value == %@ OR label CONTAINS %@", mode, mode)
        let selected = app.buttons.matching(identifier: AccessibilityIdentifier.Settings.linkBrowserMode)
            .matching(selection).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 20), "Expected browser selection: \(mode)")
    }

    func testSearchUsesMockedAlgoliaResults() throws {
        launchApp()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app, timeout: 8)
        let searchButton = assertHittable(app.buttons["Search"])
        searchButton.tap()

        let searchField = assertHittable(app.searchFields.firstMatch)
        searchField.tap()
        searchField.typeText("Migration Guide")

        let searchResults = app.collectionViews[AccessibilityIdentifier.Feed.searchResults]
        assertFullyContained(searchResults, in: app, timeout: 8)
        let migrationResult = assertHasVisibleIntersection(
            app.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)],
            in: searchResults
        )
        assertHasVisibleIntersection(app.staticTexts["Swift 6.2 Migration Guide"], in: searchResults)
        assertAbsent(app.staticTexts["Searching..."])
        assertAbsent(app.staticTexts["United Airlines 767 returns to Newark after Bluetooth name sparks alert"])

        tapPost(migrationResult)
        assertFullyContained(browserView, in: app, timeout: 8)
        collapseCommentsByTappingTitle()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
    }

    func testSearchByAuthor() throws {
        launchApp()
        assertHittable(app.buttons["Search"], timeout: 8).tap()
        let author = app.buttons[AccessibilityIdentifier.Feed.searchAuthor]
        let clear = app.buttons[AccessibilityIdentifier.Feed.clearSearchAuthor]
        let alert = app.alerts["Filter by Author"]
        let field = alert.textFields["Username"]
        assertHittable(author).tap()
        assertHittable(field)
        XCTAssertFalse(alert.buttons["Apply"].isEnabled)
        field.typeText("swiftlang")
        attachScreenshot("Enter author")
        assertHittable(alert.buttons["Apply"]).tap()

        let results = app.collectionViews[AccessibilityIdentifier.Feed.searchResults]
        let migration = results.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)]
        let release = results.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHasVisibleIntersection(migration, in: results)
        assertHasVisibleIntersection(release, in: results)
        attachScreenshot("Author only")
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.searchSortMenu]).tap()
        assertHittable(app.buttons["Recent"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.searchDateMenu]).tap()
        assertHittable(app.buttons["Past Week"]).tap()
        assertHittable(clear)
        if !app.searchFields.firstMatch.isHittable {
            assertHittable(app.buttons["Search"]).tap()
        }
        let search = assertHittable(app.searchFields.firstMatch)
        search.tap()
        search.typeText("Migration")
        assertHasVisibleIntersection(migration, in: results)
        assertAbsent(release)
        attachScreenshot("Author and keyword")
        assertHittable(clear).tap()
        assertAbsent(clear)
        assertHasVisibleIntersection(migration, in: results)
        XCTAssertEqual(search.value as? String, "Migration")
        assertHittable(author).tap()
        assertHittable(field).typeText("SwiftLang")
        assertHittable(alert.buttons["Apply"]).tap()
        assertHasVisibleIntersection(app.staticTexts["Usernames are case sensitive."], in: app)
        attachScreenshot("Case sensitive search")
        if UIDevice.current.userInterfaceIdiom == .pad {
            assertHittable(clear).tap()
            assertHasVisibleIntersection(migration, in: results)
            return
        }
        let dismiss = app.buttons.matching(NSPredicate(format: "label ==[c] 'close' OR label == 'Cancel'"))
        assertHittable(dismiss.firstMatch).tap()
        assertHittable(app.navigationBars.buttons["Top"])
        assertHittable(app.buttons["Search"]).tap()
        assertHittable(author)
        assertAbsent(clear)
    }

    func testCategoryMenuUsesMockedFeeds() throws {
        launchApp()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app, timeout: 8)
        let categoryMenu = assertHittable(app.navigationBars.buttons["Top"])
        categoryMenu.tap()
        let pool = assertHittable(app.buttons["Pool"])
        XCTAssertLessThan(app.buttons["Active"].frame.midY, pool.frame.midY)
        XCTAssertLessThan(pool.frame.midY, app.buttons["Bookmarks"].frame.midY)
        attachScreenshot("Pool in feed menu")
        pool.tap()
        let list = app.collectionViews[AccessibilityIdentifier.Feed.list]
        assertHittable(app.navigationBars.buttons["Pool"])
        assertHasVisibleIntersection(list.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)], in: list)
        XCTAssertEqual(list.buttons.matching(identifier: AccessibilityIdentifier.Feed.post(screenshotPostID)).count, 1)
        attachScreenshot("Pool second page")
        app.navigationBars.buttons["Pool"].tap()
        let askButton = assertHittable(app.buttons["Ask"])
        askButton.tap()

        assertHasVisibleIntersection(
            app.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: app
        )
        let askPost = assertHittable(app.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)])
        tapPost(askPost)
        let comments = assertFullyContained(commentsList, in: app, timeout: 8)
        assertHasVisibleIntersection(
            comments.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: comments
        )
    }

    func testTapToOpen() throws {
        launchApp()
        let feed = app.collectionViews[AccessibilityIdentifier.Feed.list]
        let title = feed.staticTexts["Swift 6.2 Released"]
        let count = feed.buttons["202 comments"]
        let settings = app.buttons[AccessibilityIdentifier.Feed.settingsButton]
        let form = app.collectionViews[AccessibilityIdentifier.Settings.form]
        let preference = app.buttons[AccessibilityIdentifier.Settings.tapToOpen]
        let compact = app.switches[AccessibilityIdentifier.Settings.compactFeed]
        let close = app.buttons[AccessibilityIdentifier.Settings.close]
        let sidebar = UIDevice.current.userInterfaceIdiom == .pad

        func openPicker() {
            assertHittable(settings, timeout: 8).tap()
            assertHittable(close)
            scroll(form, untilVisible: preference, horizontalOffset: 0.08)
            assertHittable(preference).tap()
        }

        func checkDiscussion() {
            if sidebar {
                assertHasVisibleIntersection(commentsList.staticTexts["Swift 6.2 Released"], in: commentsList)
            } else {
                assertFullyContained(expandedCommentsTitle, in: app, timeout: 8)
                edgeSwipeBack()
            }
        }

        func checkArticleAndCount(_ layout: String) {
            // On iPad the middle of the title text sits directly above the comment count.
            let frame = assertHittable(title, timeout: 8).frame
            tapAbsolutePoint(x: frame.minX + frame.width / 3, y: frame.midY)
            assertFixtureArticleLoaded()
            attachScreenshot("\(layout) article")
            if !sidebar { edgeSwipeBack() }
            let target = assertHittable(count, timeout: 8)
            attachScreenshot("\(layout) count")
            target.tap()
            checkDiscussion()
        }

        assertHittable(title, timeout: 8).tap()
        checkDiscussion()
        openPicker()
        assertHittable(app.buttons["Article"]).tap()
        assertHittable(preference).tap()
        assertHittable(app.buttons["Article"])
        attachScreenshot("Tap to Open article selected")
        app.buttons["Article"].tap()
        assertHittable(close).tap()
        checkArticleAndCount("Standard")

        assertHittable(settings).tap()
        assertHittable(close)
        scroll(form, untilVisible: compact, horizontalOffset: 0.08)
        assertHittable(compact).coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(compact.value as? String, "1")
        assertHittable(close).tap()
        checkArticleAndCount("Compact")
        assertHittable(app.navigationBars.buttons["Top"]).tap()
        assertHittable(app.buttons["Ask"]).tap()
        assertHittable(feed.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)]).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"], in: commentsList
        )
        if !sidebar { edgeSwipeBack() }
        assertHittable(app.navigationBars.buttons["Ask"]).tap()
        assertHittable(app.buttons["Top"]).tap()
        openPicker()
        assertHittable(app.buttons["Comments"]).tap()
        assertHittable(close).tap()
        assertHittable(title).tap()
        checkDiscussion()
    }

    func testArticlePreferenceAcrossStoryLists() throws {
        launchApp()
        let settings = app.buttons[AccessibilityIdentifier.Feed.settingsButton]
        assertHittable(settings, timeout: 8).tap()
        let picker = app.buttons[AccessibilityIdentifier.Settings.tapToOpen]
        let form = app.collectionViews[AccessibilityIdentifier.Settings.form]
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close])
        scroll(form, untilVisible: picker, horizontalOffset: 0.08)
        assertHittable(picker).tap()
        assertHittable(app.buttons["Article"]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()

        let story = app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        assertHittable(story).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"]).tap()
        assertHittable(app.navigationBars.buttons["Top"]).tap()
        assertHittable(app.buttons["Bookmarks"]).tap()
        assertHittable(app.navigationBars.buttons["Bookmarks"])
        assertHittable(app.staticTexts["Swift 6.2 Released"]).tap()
        assertFixtureArticleLoaded()
        edgeSwipeBack()
        assertHittable(app.buttons["Search"]).tap()
        let field = assertHittable(app.searchFields.firstMatch)
        field.tap()
        field.typeText("Migration")
        let result = app.buttons[AccessibilityIdentifier.Feed.post(searchOnlyPostID)]
        assertHittable(result).press(forDuration: 0.8)
        assertHittable(app.buttons["View Profile"]).tap()
        assertHittable(app.buttons["profile.item.48400101"]).tap()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
        edgeSwipeBack()
        assertHittable(app.buttons["profile.item.48400101"])
        edgeSwipeBack()
        assertHittable(result).tap()
        assertFixtureArticleLoaded(text: "Swift 6.2 Migration Guide")
    }

    func testBookmarkedTextPostThumbnailOpensDiscussion() throws {
        launchApp(linkBrowserMode: .inAppBrowser)
        let story = app.buttons[AccessibilityIdentifier.Feed.post(screenshotPostID)]
        let discussion = app.buttons[AccessibilityIdentifier.Feed.post(UITestFixtureReference.askPostID)]
        assertHittable(story).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()
        assertHittable(app.navigationBars.buttons["Top"]).tap()
        assertHittable(app.buttons["Ask"]).tap()
        assertHittable(discussion).press(forDuration: 0.8)
        assertHittable(app.buttons["Save Bookmark"].firstMatch).tap()
        assertHittable(app.navigationBars.buttons["Ask"]).tap()
        assertHittable(app.buttons["Bookmarks"]).tap()

        assertHittable(app.navigationBars.buttons["Bookmarks"])
        assertHittable(story)
        assertHittable(discussion)
        attachScreenshot("Bookmarked text and link posts")
        discussion.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        assertHasVisibleIntersection(
            commentsList.staticTexts["Ask HN: What are you using for iOS UI testing in 2026?"],
            in: commentsList
        )
        attachScreenshot("Text post header")
    }

    func testLoginFailureAndSuccessUseMockedAuthentication() throws {
        launchApp()

        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Feed.list], in: app, timeout: 8)
        let settingsButton = assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton])
        settingsButton.tap()
        assertFullyContained(app.collectionViews[AccessibilityIdentifier.Settings.form], in: app)
        let loginButton = assertHittable(app.buttons["Login"])
        loginButton.tap()

        let username = assertHittable(app.textFields[AccessibilityIdentifier.Login.username])
        let password = assertHittable(app.secureTextFields[AccessibilityIdentifier.Login.password])

        // Submit both attempts with Return. The keyboard can cover Sign In,
        // and the failed attempt clears the password before the retry.
        username.tap()
        username.typeText("ui-user\n")
        password.typeText("wrong\n")

        let loginFailure = assertFullyContained(app.alerts["Login Failed"], in: app)
        assertHittable(loginFailure.buttons["OK"]).tap()
        waitForNonExistence(loginFailure, timeout: 8)

        // Re-enter through the same Next action as the first attempt. The alert
        // can restore focus before the secure field accepts direct taps.
        XCTAssertEqual(assertHittable(username).value as? String, "ui-user")
        username.tap()
        username.typeText("\n")
        password.typeText("password\n")
        let accountButton = app.buttons[AccessibilityIdentifier.Settings.account]
        expectation(
            for: NSPredicate(format: "label == %@", "Logged in as ui-user"),
            evaluatedWith: accountButton
        )
        waitForExpectations(timeout: 12)
        // iOS can still offer to save a password with credential AutoFill disabled.
        let notNow = app.sheets["Save Password?"].buttons["Not Now"]
        if notNow.waitForExistence(timeout: 3) {
            notNow.tap()
            waitForNonExistence(notNow, timeout: 3)
        }
        attachScreenshot("Signed in")
        assertHittable(accountButton).tap()
        assertHittable(app.buttons["Sign Out"]).tap()
        assertHittable(app.textFields[AccessibilityIdentifier.Login.username])
        assertHittable(app.buttons[AccessibilityIdentifier.Login.close]).tap()
        assertHittable(app.buttons["Login"])
        attachScreenshot("Signed out")
        assertHittable(app.buttons[AccessibilityIdentifier.Settings.close]).tap()
        assertHittable(app.buttons[AccessibilityIdentifier.Feed.settingsButton])
        XCTAssertFalse(app.buttons["My Profile"].exists)
    }
}

extension HackersUITestCase {
    // Safari runs outside the app and cannot use its in-process WebKit fixtures.
    func launchSafariArticle(route: UITestLaunchConfiguration.Route = .feed, longThread: Bool = false, reader: Bool = false) throws {
        try launchServedArticle(
            configuration: UITestLaunchConfiguration(browserMode: .inAppBrowser, route: route, safariReaderMode: reader),
            longThread: longThread
        )
    }

    /// Serves linked pages over loopback, because in-process HTML fixtures have no page history.
    /// Each has its own background color so a screenshot shows which one is visible.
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
        let html = """
        <!doctype html><html lang="en"><head><title>\(title)</title>
        <meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body><article><h1>\(title)</h1><p>\(body)</p></article></body></html>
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
        // On Duo's vertical toolbar the same X is exposed as Cancel.
        let close = app.buttons.matching(NSPredicate(
            format: "identifier == 'CancelBarItemButton' OR label == 'Done' OR label == 'Close'"
        )).firstMatch
        // Wait for the remote Safari service before sampling the button's position.
        // Its button may be visible before the host process considers it hittable.
        guard close.waitForExistence(timeout: 60) else {
            attachScreenshot("Safari close control missing")
            XCTFail("Safari did not present a close control")
            return
        }
        // The remote service can show its toolbar well before requesting the
        // page. Each presentation uses a new, uncached loopback response.
        guard safariArticleSent.wait(timeout: .now() + 45) == .success else {
            attachScreenshot("Safari fixture response missing")
            XCTFail("The loopback server did not finish sending the article")
            return
        }
        // Reader can replace the document and ignore taps during its transition.
        // Wait for the served text, not just Safari's initial toolbar.
        let article = app.webViews.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Swift brings improvements to concurrency")
        ).firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 45), "Safari did not display the article after the fixture sent it")
        let navigation = app.webViews.buttons["Fixture site menu"]
        if reader {
            // Reader strips interactive controls but can preserve plain navigation text.
            XCTAssertTrue(navigation.waitForNonExistence(timeout: 30))
        } else {
            XCTAssertTrue(navigation.waitForExistence(timeout: 45))
        }
        assertHasVisibleIntersection(article, in: app)
        afterLoading()
        let viewport = app.frame
        let frame = try XCTUnwrap(waitForStableFrame(of: close, timeout: 20) {
            isMeaningfullyVisible($0, in: viewport)
        }, "Expected Safari's close control to be visible")
        attachScreenshot("Safari article presentation")
        assertAbsent(app.webViews[AccessibilityIdentifier.Browser.fixtureArticle], timeout: 1)
        tapAbsolutePoint(x: frame.midX, y: frame.midY)
        assertAbsent(close, timeout: 8)
    }
}
