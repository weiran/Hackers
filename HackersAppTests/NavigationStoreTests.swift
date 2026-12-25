import Domain
import Foundation
@testable import Hackers
import Shared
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
        var dimReadPosts = true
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
        let store = NavigationStore()
        let external = samplePost(id: 10, url: "https://example.com/article")
        let internalItem = samplePost(id: 11, url: "https://news.ycombinator.com/item?id=11")

        store.showPostLink(external, presentation: .collapsedBrowser)
        #expect(store.detailRoot == .postBrowser(post: external, presentation: .collapsedBrowser))
        #expect(store.preferredCompactColumn == .detail)

        store.showPostLink(internalItem, presentation: .collapsedBrowser)
        #expect(store.detailRoot == .comments(postID: 11))
    }

    @Test("openURLInPrimaryContext respects scheme, HN items, browser mode, Reader, and iOS 27.3 compact Safari")
    func openURLInPrimaryContextRoutingMatrix() throws {
        let settings = StubSettings()
        var adaptiveSafari = false
        let store = NavigationStore(
            settingsProvider: { settings },
            prefersAdaptiveDarkModeSafari: { adaptiveSafari },
            dismissInAppBrowser: {}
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

        // Regular width (or iOS < 27.3) keeps the detail column web view and pushes onto detailPath.
        adaptiveSafari = false
        #expect(store.openURLInPrimaryContext(external))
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
        let store = NavigationStore()
        store.showPost(withId: 77)
        store.setCommentScrollAnchor(900, for: 77)
        #expect(store.commentScrollAnchor(for: 77) == 900)

        store.showProfile("pg", fromFeed: false)
        #expect(store.detailPath == [.profile("pg")])

        store.showProfile("dang", fromFeed: true)
        #expect(store.detailRoot == .profile("dang"))
        #expect(store.detailPath.isEmpty)

        store.showInbox("weiran")
        #expect(store.detailRoot == .profile("weiran", replies: true))

        store.selectPostType(.ask)
        #expect(store.selectedPostType == .ask)
        #expect(store.detailRoot == nil)
        #expect(store.commentScrollAnchor(for: 77) == nil)
    }

    @Test("Deep links dismiss sheets, cancel superseded links, and reject invalid URLs")
    func handleOpenURLCancelsSupersededLinksAndValidatesParameters() async throws {
        let bundleID = try #require(Bundle.main.bundleIdentifier)
        var dismissCount = 0
        var firstContinuation: CheckedContinuation<Void, Never>?

        let store = NavigationStore(
            dismissInAppBrowser: {
                dismissCount += 1
                if dismissCount == 1 {
                    await withCheckedContinuation { continuation in
                        firstContinuation = continuation
                    }
                }
            }
        )

        // Wrong scheme and invalid IDs are ignored.
        store.handleOpenURL(try #require(URL(string: "other.scheme://widget?id=10&source=news&open=article")))
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://widget?id=0&source=news")))
        store.handleOpenURL(try #require(URL(string: "\(bundleID)://item?id=-5")))
        #expect(dismissCount == 0)
        #expect(store.widgetRequest == nil)

        store.showingSettings = true
        store.showingLogin = true

        // First widget deep link suspends during browser dismissal.
        let firstURL = try #require(URL(string: "\(bundleID)://widget?id=100&source=news&open=article"))
        store.handleOpenURL(firstURL)
        #expect(!store.showingSettings)
        #expect(!store.showingLogin)

        // Yield until the first task reaches dismissInAppBrowser.
        while firstContinuation == nil {
            await Task.yield()
        }

        // Second item deep link supersedes the first.
        let secondURL = try #require(URL(string: "\(bundleID)://item?id=200"))
        store.handleOpenURL(secondURL)

        // Release the cancelled first task and let both tasks settle.
        firstContinuation?.resume()
        for _ in 0..<20 where store.detailRoot != .comments(postID: 200) {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(store.widgetRequest == nil, "Cancelled first widget request should not overwrite second deep link")
        #expect(store.detailRoot == .comments(postID: 200))
    }
}
