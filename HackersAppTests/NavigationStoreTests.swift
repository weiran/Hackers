import Domain
import Foundation
@testable import Hackers
import Shared
import SwiftUI
import Testing

@Suite("NavigationStore Tests")
@MainActor
struct NavigationStoreTests {
    private final class StubSettings: SettingsUseCase, @unchecked Sendable {
        var safariReaderMode = false
        var linkBrowserMode: LinkBrowserMode = .inAppBrowser
        var showThumbnails = true
        var rememberFeedCategory = false
        var lastFeedCategory: PostType?
        var textSize: TextSize = .medium
        var tapToOpen: TapToOpen = .comments
        var compactFeedDesign = false
        var readPostsDisplay: ReadPostsDisplay = .dim
        var swipeCollapseThreads = true
        var showNextCommentButton = true
        func clearCache() async {}
        func cacheUsageBytes() async -> Int64 { 0 }
    }

    private func samplePost(id: Int, url: String) -> Post {
        Post(
            id: id,
            url: URL(string: url)!,
            title: "Post \(id)",
            age: "1h",
            commentsCount: 5,
            by: "author",
            score: 10,
            postType: .news,
            upvoted: false
        )
    }

    @Test("showPostLink routes external links to browser and HN item links to comments")
    func showPostLinkRoutesByURLKind() {
        let store = ReadingNavigation()
        let external = samplePost(id: 10, url: "https://example.com/article")
        let internalItem = samplePost(id: 11, url: "https://news.ycombinator.com/item?id=11")

        store.showPostLink(external, presentation: .collapsedBrowser)
        #expect(store.detailRoot == .postBrowser(post: external, presentation: .collapsedBrowser))
        #expect(store.preferredCompactColumn == .detail)

        store.showPostLink(internalItem, presentation: .collapsedBrowser)
        #expect(store.detailRoot == .comments(postID: 11))
    }

    @Test("openURLInPrimaryContext respects scheme, HN items, browser mode, Reader, and where iOS 27.3 shows Safari")
    func openURLInPrimaryContextRoutingMatrix() throws {
        let settings = StubSettings()
        var adaptiveSafari = false
        var safariPresenter = false
        let store = ReadingNavigation(
            settingsProvider: { settings },
            prefersAdaptiveDarkModeSafari: { adaptiveSafari },
            usesSafariPresenter: { safariPresenter }
        )

        let mailto = try #require(URL(string: "mailto:test@example.com"))
        #expect(!store.openURLInPrimaryContext(mailto))

        // Hacker News item URLs always open in comments regardless of browser mode.
        settings.linkBrowserMode = .systemBrowser
        let hnItem = try #require(URL(string: "https://news.ycombinator.com/item?id=42"))
        #expect(store.openURLInPrimaryContext(hnItem))
        #expect(store.detailRoot == .comments(postID: 42))

        // External URL in System Browser defers to external opener.
        let external = try #require(URL(string: "https://swift.org"))
        #expect(!store.openURLInPrimaryContext(external))

        // In-App Browser with Reader enabled defers to Safari Services.
        settings.linkBrowserMode = .inAppBrowser
        settings.safariReaderMode = true
        #expect(!store.openURLInPrimaryContext(external))

        // In-App Browser on compact iOS 27.3+ defers to Safari for Adaptive Dark Mode.
        settings.safariReaderMode = false
        adaptiveSafari = true
        #expect(!store.openURLInPrimaryContext(external))
        #expect(store.safariURL == nil)

        // Wide windows and iPhone Duo show Safari over the detail screen, which stays put underneath.
        safariPresenter = true
        store.showListSheet(.profile)
        #expect(store.openURLInPrimaryContext(external, pushOntoDetailStack: false))
        #expect(store.listSheet == nil)
        #expect(store.safariURL == external)
        #expect(store.detailRoot == .comments(postID: 42))
        #expect(store.detailPath.isEmpty)
        store.safariURL = nil

        // Reader still covers the window at every width.
        settings.safariReaderMode = true
        #expect(!store.openURLInPrimaryContext(external))
        #expect(store.safariURL == nil)
        settings.safariReaderMode = false

        // Older systems keep the detail column web view and push onto detailPath.
        adaptiveSafari = false
        #expect(store.openURLInPrimaryContext(external))
        #expect(store.safariURL == nil)
        #expect(store.detailPath == [.web(external)])

        // Dismissing pops detailPath first, then clears detailRoot.
        store.dismissDetail()
        #expect(store.detailPath.isEmpty)
        #expect(store.detailRoot == .comments(postID: 42))
        store.dismissDetail()
        #expect(store.detailRoot == nil)
        #expect(store.preferredCompactColumn == .sidebar)
    }

    @Test("Profile navigation and scroll anchors behave across root and pushed transitions")
    func profileAndScrollAnchorTransitions() {
        let store = ReadingNavigation()
        store.showPost(withId: 77)
        store.setCommentScrollAnchor(900, for: 77)
        #expect(store.commentScrollAnchor(for: 77) == 900)

        store.showProfile("pg", fromFeed: false)
        #expect(store.detailPath == [.profile("pg")])

        store.showProfile("dang", fromFeed: true)
        #expect(store.detailRoot == .profile("dang"))
        #expect(store.detailPath.isEmpty)

        store.selectPostType(.ask)
        #expect(store.selectedPostType == .ask)
        #expect(store.detailRoot == nil)
        #expect(store.commentScrollAnchor(for: 77) == nil)
    }

    @Test("Showing another screen closes the article Safari has open", arguments: [
        { $0.showPost(withId: 7) },
        { $0.showProfile("pg", fromFeed: true) },
        { $0.selectPostType(.ask) }
    ] as [@MainActor @Sendable (ReadingNavigation) -> Void])
    func navigationClosesSafari(navigate: @MainActor @Sendable (ReadingNavigation) -> Void) {
        let store = ReadingNavigation()
        store.showPost(withId: 42)
        store.safariURL = URL(string: "https://swift.org")

        navigate(store)

        #expect(store.safariURL == nil)
    }

    @Test("Each place keeps its own detail, path and reading position")
    func separateReadingStacks() {
        let store = NavigationStore(isPad: false)
        #expect(AppDestination.allCases == [.feed, .bookmarks, .history, .search])
        #expect(store.destination == .feed)
        store.feed.showPost(withId: 77)
        store.feed.setCommentScrollAnchor(42, for: 77)
        store.feed.showProfile("pg", fromFeed: false)
        for place in [AppDestination.bookmarks, .history, .search] {
            store.destination = place
            #expect(store.current.detailRoot == nil)
            #expect(store.current.preferredCompactColumn == .sidebar)
            store.current.showPost(withId: 77)
            #expect(store.current.detailPath.isEmpty)
            #expect(store.current.commentScrollAnchor(for: 77) == nil)
            store.current.setCommentScrollAnchor(91, for: 77)
        }
        store.destination = .feed
        #expect(store.current.detailRoot == .comments(postID: 77))
        #expect(store.current.detailPath == [.profile("pg")])
        #expect(store.current.commentScrollAnchor(for: 77) == 42)
        #expect(store.current.preferredCompactColumn == .detail)
    }

    @Test("Opening a reply dismisses the sheet and replaces the active detail, while pushed profiles keep Back")
    func replyDestinations() {
        let store = NavigationStore(isPad: true)
        store.destination = .history
        let reading = store.current
        reading.listSheet = .replies
        #expect(reading.preferredCompactColumn == .content)
        reading.showDiscussion(postID: 1, target: 12, fromList: true)
        #expect(reading.listSheet == nil)
        #expect(store.destination == .history)
        reading.setCommentScrollAnchor(12, for: 1)
        reading.showProfile("pg", fromFeed: false)
        reading.showDiscussion(postID: 2, target: 23, fromList: false)
        #expect(reading.detailPath == [.profile("pg"), .comments(postID: 2, target: 23)])
        reading.showDiscussion(postID: 1, target: 13, fromList: true)
        #expect(reading.detailRoot == .comments(postID: 1, target: 13))
        #expect(reading.commentScrollAnchor(for: 1) == nil)
        #expect(reading.detailPath.isEmpty)
        #expect(reading.preferredCompactColumn == .detail)
        reading.dismissDetail()
        #expect(reading.preferredCompactColumn == .content)
    }

    @Test("Incoming links dismiss list sheets without resetting another tab", arguments: ListSheet.allCases)
    func deepLinksCloseListSheets(sheet: ListSheet) throws {
        let store = NavigationStore(isPad: false, dismissInAppBrowser: {})
        store.destination = .search
        let search = store.current
        search.showPost(withId: 77)
        search.listSheet = sheet
        let bundleID = try #require(Bundle.main.bundleIdentifier)
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://item?id=100")))
        #expect(search.listSheet == nil)
        #expect(search.detailRoot == .comments(postID: 77))
        #expect(store.destination == .feed)
    }

    @Test("The system expanding the iPad window must not reopen a dismissed sidebar")
    func sidebarStaysDismissed() {
        let store = NavigationStore(isPad: true)
        store.columnVisibility = .all
        store.reconcileSidebar()
        #expect(store.columnVisibility == .doubleColumn)
        store.showSidebar(compact: true)
        store.reconcileSidebar()
        #expect(store.columnVisibility == .all)
        #expect(store.current.preferredCompactColumn == .sidebar)
        store.select(.search)
        #expect(store.current.preferredCompactColumn == .content)
        store.columnVisibility = .all
        store.reconcileSidebar()
        #expect(store.columnVisibility == .doubleColumn)
    }

    @Test("Picking a destination closes the iPad sidebar, even when reselecting")
    func sidebarSelection() {
        let store = NavigationStore(isPad: true)
        #expect(store.columnVisibility == .doubleColumn)
        for place in [AppDestination.feed, .bookmarks, .history, .search, .feed] {
            store.showSidebar(compact: false)
            store.select(place)
            #expect(store.destination == place)
            #expect(store.columnVisibility == .doubleColumn)
            #expect(store.current.preferredCompactColumn == .content)
        }
    }

    // Failure mode: Safari covers a folded iPhone Duo, so the presenter only hears that the
    // article is closed after Safari has gone. A URL still set by then puts the article back
    // over the story the link opens.
    @Test("Deep links close the article before dismissing Safari", arguments: [
        "widget?id=100&source=news&open=discussion",
        "widget?id=100&source=news&open=article",
        "item?id=100"
    ])
    func deepLinksCloseSafariFirst(link: String) async throws {
        let bundleID = try #require(Bundle.main.bundleIdentifier)
        var urlsWhenDismissed: [URL?] = []
        weak var search: ReadingNavigation?
        let store = NavigationStore(dismissInAppBrowser: { urlsWhenDismissed.append(search?.safariURL) })
        store.destination = .search
        search = store.current
        store.showingWhatsNew = true
        store.current.showPost(withId: 777)
        store.columnVisibility = .all
        store.current.safariURL = URL(string: "https://swift.org")

        store.handleOpenURL(try #require(URL(string: "\(bundleID)://\(link)")))
        let deadline = ContinuousClock.now + .seconds(2)
        while urlsWhenDismissed.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(urlsWhenDismissed == [nil])
        #expect(!store.showingWhatsNew)
        #expect(store.columnVisibility == .doubleColumn)
        #expect(store.destination == .feed)
        #expect(store.navigation(for: .search).detailRoot == .comments(postID: 777))
        #expect(store.navigation(for: .search).safariURL == nil)
        if link.hasPrefix("widget") {
            #expect(store.feed.widgetRequest?.id == 100)
        } else {
            #expect(store.feed.detailRoot == .comments(postID: 100))
        }
    }

    @Test("Leaving Feed during browser dismissal cancels the pending route")
    func leavingFeedCancelsRoute() async throws {
        let bundleID = try #require(Bundle.main.bundleIdentifier)
        var dismissed = false
        let store = NavigationStore(dismissInAppBrowser: { dismissed = true })
        store.feed.showPost(withId: 77)
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://item?id=100")))
        store.destination = .bookmarks
        let deadline = ContinuousClock.now + .seconds(2)
        while !dismissed && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(dismissed)
        #expect(store.destination == .bookmarks)
        #expect(store.feed.detailRoot == .comments(postID: 77))
    }

    @Test("Deep links dismiss sheets, cancel superseded links, and reject invalid URLs")
    func handleOpenURLCancelsSupersededLinksAndValidatesParameters() async throws {
        let bundleID = try #require(Bundle.main.bundleIdentifier)
        var dismissCount = 0
        var firstTaskFinished = false
        var firstContinuation: CheckedContinuation<Void, Never>?

        let store = NavigationStore(
            dismissInAppBrowser: {
                dismissCount += 1
                if dismissCount == 1 {
                    await withCheckedContinuation { continuation in
                        firstContinuation = continuation
                    }
                    firstTaskFinished = true
                }
            }
        )
        defer {
            if let pending = firstContinuation {
                firstContinuation = nil
                pending.resume()
            }
        }

        store.destination = .bookmarks
        // Wrong scheme and invalid IDs are ignored even after yielding to main-actor tasks.
        store.handleOpenURL(try #require(URL(string: "other.scheme://widget?id=10&source=news&open=article")))
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://widget?id=0&source=news")))
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://item?id=-5")))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(store.destination == .bookmarks)
        #expect(dismissCount == 0)
        #expect(store.feed.widgetRequest == nil)
        #expect(store.current.detailRoot == nil)

        store.current.showingSettings = true
        store.current.showingLogin = true

        // First widget deep link suspends during browser dismissal.
        let firstURL = try #require(URL(string: "\(bundleID)://widget?id=100&source=news&open=article"))
        store.handleOpenURL(firstURL)
        #expect(store.destination == .feed)
        #expect(!store.navigation(for: .bookmarks).showingSettings)
        #expect(!store.navigation(for: .bookmarks).showingLogin)
        #expect(!store.current.showingSettings)
        #expect(!store.current.showingLogin)

        let startDeadline = ContinuousClock.now + .seconds(2)
        while firstContinuation == nil && ContinuousClock.now < startDeadline && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let pending = try #require(firstContinuation, "Expected first deep link to suspend in dismissInAppBrowser")
        firstContinuation = nil

        // Second item deep link supersedes the first.
        let secondURL = try #require(URL(string: "\(bundleID)://item?id=200"))
        store.handleOpenURL(secondURL)

        // Release the cancelled first task and wait for BOTH tasks to settle.
        pending.resume()
        let settleDeadline = ContinuousClock.now + .seconds(2)
        while (!firstTaskFinished || store.current.detailRoot != .comments(postID: 200))
            && ContinuousClock.now < settleDeadline
            && !Task.isCancelled
        {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(firstTaskFinished, "Cancelled first task should have finished running")
        #expect(store.feed.widgetRequest == nil, "Cancelled first widget request should not overwrite second deep link")
        #expect(store.current.detailRoot == .comments(postID: 200))
    }
}
