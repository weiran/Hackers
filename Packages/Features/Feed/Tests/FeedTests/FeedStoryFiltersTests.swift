//
//  FeedStoryFiltersTests.swift
//  FeedTests
//

import Domain
@testable import Feed
import Foundation
import Shared
import Testing

@Suite("FeedViewModel Story Filters", .serialized)
@MainActor
struct FeedStoryFiltersTests {
    @Test("Story filters hide matching phrases and domains with proper boundaries on load")
    func filtersHideMatchingStoriesOnLoad() async throws {
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 1, title: "The Age of AI", url: "https://tech.org/ai"),
                makePost(id: 2, title: "He said hello", url: "https://tech.org/said"),
                makePost(id: 3, title: "Blog post", url: "https://blog.example.com/1"),
                makePost(id: 4, title: "Unrelated domain", url: "https://notexample.com/1"),
                makePost(id: 5, title: "Fixture Labs is hiring an iOS engineer", url: "https://acme.com/jobs")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase(
            filters: StoryFilters(phrases: ["AI", "is hiring"], domains: ["example.com"])
        )
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.loadFeed()

        #expect(viewModel.posts.map(\.id) == [2, 4])
        #expect(!viewModel.isAllFilteredOut)
        #expect(!viewModel.isAllCaughtUp)
    }

    @Test("Adding and removing phrase hides and restores story in original position")
    func addingAndRemovingPhraseHidesAndRestoresStory() async throws {
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 1, title: "First story", url: "https://swift.org/1"),
                makePost(id: 2, title: "Fixture Labs is hiring an iOS engineer", url: "https://acme.com/jobs"),
                makePost(id: 3, title: "Third story", url: "https://sqlite.org/3")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase()
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.loadFeed()
        #expect(viewModel.posts.map(\.id) == [1, 2, 3])

        _ = try await filtersController.addPhrase("is hiring")
        await Task.yield()
        #expect(viewModel.posts.map(\.id) == [1, 3])

        _ = try await filtersController.removePhrase("is hiring")
        await Task.yield()
        #expect(viewModel.posts.map(\.id) == [1, 2, 3])
    }

    @Test("Context-menu hideDomain and unhideDomain preserve order and annotations")
    func hideAndUnhideDomainRestoresPostInPlace() async {
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 10, title: "Story A", url: "https://www.example.com/a"),
                makePost(id: 11, title: "Story B", url: "https://swift.org/b"),
                makePost(id: 12, title: "Story C", url: "https://blog.example.com/c")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase()
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.loadFeed()
        viewModel.markPostRead(viewModel.posts[0])
        #expect(viewModel.posts.map(\.id) == [10, 11, 12])

        let hidden = await viewModel.hideDomain("example.com")
        #expect(hidden)
        #expect(viewModel.posts.map(\.id) == [11])

        let restored = await viewModel.unhideDomain("example.com")
        #expect(restored)
        #expect(viewModel.posts.map(\.id) == [10, 11, 12])
        #expect(viewModel.posts[0].isRead == true)
    }

    @Test("Cursor pagination advances past pages hidden by story filters using raw cursor ID")
    func cursorPaginationAdvancesPastFilteredPages() async {
        let postUseCase = SequencedPostUseCase(pages: [
            [makePost(id: 100, title: "Acme is hiring", url: "https://acme.com/1", type: .jobs)],
            [makePost(id: 90, title: "Beta is hiring", url: "https://beta.com/2", type: .jobs)],
            [makePost(id: 80, title: "Open engineering role", url: "https://gamma.com/3", type: .jobs)]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase(filters: StoryFilters(phrases: ["is hiring"]))
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.changePostType(.jobs)

        #expect(viewModel.posts.map(\.id) == [80])
        #expect(postUseCase.requestedCursors == [nil, 100, 90])
    }

    @Test("Live domain hide that empties current page backfills next page and undo restores without duplicates")
    func liveHideBackfillsNextPageAndUndoRestoresCleanly() async {
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 1, title: "Example One", url: "https://example.com/1"),
                makePost(id: 2, title: "Example Two", url: "https://blog.example.com/2")
            ],
            [
                makePost(id: 3, title: "Swift News", url: "https://swift.org/3")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase()
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.loadFeed()
        #expect(viewModel.posts.map(\.id) == [1, 2])

        _ = await viewModel.hideDomain("example.com")
        // Allow backfill task to load page 2.
        for _ in 0 ..< 20 where viewModel.posts.isEmpty {
            await Task.yield()
        }
        #expect(viewModel.posts.map(\.id) == [3])

        _ = await viewModel.unhideDomain("example.com")
        #expect(viewModel.posts.map(\.id) == [1, 2, 3])
    }

    @Test("Filters do not hide stories in Bookmarks, Search, or Profiles")
    func filtersDoNotAffectBookmarksSearchOrProfiles() async throws {
        let matchingPost = makePost(id: 42, title: "Acme is hiring", url: "https://example.com/42")
        let bookmarksUseCase = InMemoryBookmarksUseCase(posts: [matchingPost])
        let searchUseCase = StubFilteredSearchUseCase(posts: [matchingPost])
        let filtersUseCase = InMemoryStoryFiltersUseCase(
            filters: StoryFilters(phrases: ["is hiring"], domains: ["example.com"])
        )
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)

        let libraryVM = FeedViewModel(
            postUseCase: SequencedPostUseCase(pages: []),
            voteUseCase: NoopVoteUseCase(),
            settingsUseCase: InMemorySettingsUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: bookmarksUseCase, notificationCenter: center),
            readStatusController: ReadStatusController(
                readStatusUseCase: InMemoryReadStatusUseCase(), notificationCenter: center
            ),
            storyFiltersController: filtersController,
            searchUseCase: searchUseCase,
            library: true
        )
        await libraryVM.loadFeed()
        #expect(libraryVM.posts.map(\.id) == [42])

        let searchVM = makeViewModel(
            postUseCase: SequencedPostUseCase(pages: []),
            searchUseCase: searchUseCase,
            storyFiltersController: filtersController
        )
        searchVM.updateSearchQuery("hiring")
        for _ in 0 ..< 30 where searchVM.isSearchInProgress {
            await Task.yield()
        }
        #expect(searchVM.searchResults.map(\.id) == [42])

        let profileResolved = searchVM.profilePost(matchingPost)
        #expect(profileResolved.id == 42)
    }

    @Test("Interactions with hidden read posts keep filtered stories hidden even on Show Read Posts")
    func interactionWithHiddenReadPosts() async {
        let settings = InMemorySettingsUseCase(readPostsDisplay: .hide)
        let readUseCase = InMemoryReadStatusUseCase(readIDs: [1, 2])
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 1, title: "Read Allowed Story", url: "https://swift.org/1"),
                makePost(id: 2, title: "Read Filtered is hiring", url: "https://example.com/2"),
                makePost(id: 3, title: "Unread Filtered is hiring", url: "https://example.com/3")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase(filters: StoryFilters(phrases: ["is hiring"]))
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(
            postUseCase: postUseCase,
            settingsUseCase: settings,
            readStatusUseCase: readUseCase,
            storyFiltersController: filtersController
        )

        await viewModel.loadFeed()
        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.isAllCaughtUp)
        #expect(!viewModel.isAllFilteredOut)

        // Show Read Posts reveals only post 1, never leaking filtered post 2 or 3.
        viewModel.showReadPosts()
        #expect(viewModel.posts.map(\.id) == [1])
        #expect(!viewModel.isAllCaughtUp)
    }

    @Test("All stories hidden solely by story filters shows all-filtered state instead of all-caught-up")
    func allStoriesFilteredOutShowsFilteredEmptyState() async throws {
        let postUseCase = SequencedPostUseCase(pages: [
            [makePost(id: 99, title: "Fixture Labs is hiring an iOS engineer", url: "https://example.com/jobs")]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase(filters: StoryFilters(phrases: ["is hiring"]))
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(postUseCase: postUseCase, storyFiltersController: filtersController)

        await viewModel.loadFeed()
        #expect(viewModel.posts.isEmpty)
        #expect(!viewModel.isAllCaughtUp)
        #expect(viewModel.isAllFilteredOut)

        // Removing the filter brings the story back and clears the empty state.
        _ = try await filtersController.removePhrase("is hiring")
        await Task.yield()
        #expect(viewModel.posts.map(\.id) == [99])
        #expect(!viewModel.isAllFilteredOut)
    }

    @Test("Adding a story filter does not hide a newly read post that stayed visible during reading")
    func addingStoryFilterKeepsNewlyReadPostVisible() async throws {
        let settings = InMemorySettingsUseCase(readPostsDisplay: .hide)
        let postUseCase = SequencedPostUseCase(pages: [
            [
                makePost(id: 1, title: "Keep reading me", url: "https://swift.org/1"),
                makePost(id: 2, title: "Hide me by domain", url: "https://example.com/2")
            ]
        ])
        let filtersUseCase = InMemoryStoryFiltersUseCase()
        let center = NotificationCenter()
        let filtersController = StoryFiltersController(storyFiltersUseCase: filtersUseCase, notificationCenter: center)
        let viewModel = makeViewModel(
            postUseCase: postUseCase,
            settingsUseCase: settings,
            storyFiltersController: filtersController
        )

        await viewModel.loadFeed()
        #expect(viewModel.posts.map(\.id) == [1, 2])

        // Mark post 1 read while reading; #418 keeps it visible in place.
        viewModel.markPostRead(viewModel.posts[0])
        #expect(viewModel.posts.map(\.id) == [1, 2])

        // Hiding example.com removes only post 2; post 1 stays in place.
        _ = await viewModel.hideDomain("example.com")
        #expect(viewModel.posts.map(\.id) == [1])
    }

    // MARK: - Helpers

    private func makeViewModel(
        postUseCase: any PostUseCase,
        settingsUseCase: any SettingsUseCase = InMemorySettingsUseCase(),
        readStatusUseCase: any ReadStatusUseCase = InMemoryReadStatusUseCase(),
        searchUseCase: any SearchUseCase = StubFilteredSearchUseCase(posts: []),
        storyFiltersController: StoryFiltersController
    ) -> FeedViewModel {
        let center = storyFiltersController.notificationCenter
        return FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: NoopVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(
                bookmarksUseCase: InMemoryBookmarksUseCase(posts: []), notificationCenter: center
            ),
            readStatusController: ReadStatusController(
                readStatusUseCase: readStatusUseCase, notificationCenter: center
            ),
            storyFiltersController: storyFiltersController,
            searchUseCase: searchUseCase
        )
    }

    private func makePost(
        id: Int,
        title: String,
        url: String,
        type: PostType = .news
    ) -> Post {
        Post(
            id: id,
            url: URL(string: url)!,
            title: title,
            age: "1h",
            commentsCount: 5,
            by: "tester",
            score: 42,
            postType: type,
            upvoted: false
        )
    }
}

private final class SequencedPostUseCase: PostUseCase, @unchecked Sendable {
    private var pages: [[Post]]
    private var nextIndex = 0
    private(set) var requestedCursors: [Int?] = []

    init(pages: [[Post]]) {
        self.pages = pages
    }

    func getPosts(type _: PostType, page _: Int, nextId: Int?) async throws -> [Post] {
        requestedCursors.append(nextId)
        guard nextIndex < pages.count else { return [] }
        defer { nextIndex += 1 }
        return pages[nextIndex]
    }

    func getPost(id _: Int) async throws -> Post {
        throw HackersKitError.scraperError
    }
}

private actor InMemoryStoryFiltersUseCase: StoryFiltersUseCase {
    private var current: StoryFilters

    init(filters: StoryFilters = .empty) {
        current = filters
    }

    func filters() async -> StoryFilters { current }

    func addPhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.addingPhrase(phrase)
        return current
    }

    func removePhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.removingPhrase(phrase)
        return current
    }

    func addDomain(_ domain: String) async throws -> StoryFilters {
        current = current.addingDomain(domain)
        return current
    }

    func removeDomain(_ domain: String) async throws -> StoryFilters {
        current = current.removingDomain(domain)
        return current
    }
}

private actor InMemoryBookmarksUseCase: BookmarksUseCase {
    private var posts: [Post]

    init(posts: [Post]) {
        self.posts = posts
    }

    func bookmarkedIDs() async -> Set<Int> { Set(posts.map(\.id)) }
    func bookmarkedPosts() async -> [Post] { posts }
    func toggleBookmark(post _: Post) async throws -> Bool { false }
}

private actor InMemoryReadStatusUseCase: ReadStatusUseCase {
    private var readIDs: Set<Int>

    init(readIDs: Set<Int> = []) {
        self.readIDs = readIDs
    }

    func readPostIDs() async -> Set<Int> { readIDs }
    func markPostRead(id: Int) async { readIDs.insert(id) }
}

private final class StubFilteredSearchUseCase: SearchUseCase, @unchecked Sendable {
    private let posts: [Post]

    init(posts: [Post]) {
        self.posts = posts
    }

    func searchPosts(
        query _: String,
        author _: String?,
        sort _: SearchSort,
        dateRange _: SearchDateRange,
        page: Int,
        hitsPerPage _: Int
    ) async throws -> SearchResultsPage {
        SearchResultsPage(posts: posts, page: page, totalPages: 1, totalResults: posts.count, hasMore: false)
    }
}

private final class NoopVoteUseCase: VoteUseCase, @unchecked Sendable {
    func upvote(post _: Post) async throws {}
    func upvote(comment _: Domain.Comment, for _: Post) async throws {}
    func unvote(post _: Post) async throws {}
    func unvote(comment _: Domain.Comment, for _: Post) async throws {}
}

private final class InMemorySettingsUseCase: SettingsUseCase, @unchecked Sendable {
    var safariReaderMode = false
    var linkBrowserMode: LinkBrowserMode = .inAppBrowser
    var showThumbnails = true
    var tapToOpen: TapToOpen = .comments
    var rememberFeedCategory = false
    var lastFeedCategory: PostType?
    var textSize: TextSize = .medium
    var compactFeedDesign = false
    var readPostsDisplay: ReadPostsDisplay
    var swipeCollapseThreads = true
    var showNextCommentButton = true

    init(readPostsDisplay: ReadPostsDisplay = .dim) {
        self.readPostsDisplay = readPostsDisplay
    }

    func clearCache() async {}
    func cacheUsageBytes() async -> Int64 { 0 }
}
