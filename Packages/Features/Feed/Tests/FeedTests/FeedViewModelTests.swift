//
//  FeedViewModelTests.swift
//  FeedTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import Foundation
@testable import Feed
import Shared
import Testing

@Suite("FeedViewModel", .serialized)
struct FeedViewModelTests {
    @MainActor
    @Test("Load failure surfaces error state and stops spinner")
    func loadFeedFailure() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.failure(StubError.network))
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        let searchUseCase = StubSearchUseCase()
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )

        await viewModel.loadFeed()

        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.error is StubError)
        #expect(viewModel.isLoading == false)
    }

    @MainActor
    @Test("Next page appends unique posts without duplicates")
    func loadNextPageAppendsUniquePosts() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1), SampleData.post(id: 2)]))
        postUseCase.enqueue(.success([SampleData.post(id: 2), SampleData.post(id: 3)]))
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )
        await viewModel.loadFeed()
        await viewModel.loadNextPage()

        let ids = viewModel.posts.map(\.id)
        #expect(ids == [1, 2, 3])
        #expect(viewModel.isLoadingMore == false)
    }

    @MainActor
    @Test("A late Pool page cannot change the new feed or its cursor", arguments: [false, true])
    func switchingFeedsWhilePaging(failure: Bool) async {
        let posts = StubPostUseCase()
        posts.enqueue(.success([SampleData.post(id: 10)]))
        posts.enqueue(failure ? .failure(StubError.network) : .success([SampleData.post(id: 9)]))
        posts.enqueue(.success([SampleData.post(id: 20)]))
        posts.enqueue(.success([SampleData.post(id: 21), SampleData.post(id: 21)]))
        let model = FeedViewModel(
            postUseCase: posts, voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        )
        await model.changePostType(.pool)
        posts.beforeResponse = { [weak model] type, cursor in
            if type == .pool, cursor == 10 { await model?.changePostType(.ask) }
        }

        await model.loadNextPage()
        #expect(model.posts.map(\.id) == [20])
        #expect(model.paginationError == nil)
        #expect(!model.isLoadingMore)
        await model.loadNextPage()
        #expect(model.posts.map(\.id) == [20, 21])
        #expect(posts.requestedPages == [1, 1, 1, 2])
    }

    @MainActor
    @Test("Failed next page is retried instead of skipped")
    func failedNextPageRetriesSamePage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.failure(StubError.network))
        postUseCase.enqueue(.success([SampleData.post(id: 2)]))
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        )

        await viewModel.loadFeed()
        await viewModel.loadNextPage()
        #expect(viewModel.paginationError is StubError)
        await viewModel.loadNextPage()

        #expect(postUseCase.requestedPages == [1, 2, 2])
        #expect(viewModel.posts.map(\.id) == [1, 2])
        #expect(viewModel.paginationError == nil)
    }

    @MainActor
    @Test("Voting delegates to use case and propagates errors")
    func voteDelegatesToUseCase() async throws {
        let post = SampleData.post(id: 7)
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([post]))
        let voteUseCase = StubVoteUseCase()
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: voteUseCase,
            bookmarksController: bookmarksController
        )
        await viewModel.loadFeed()

        try await viewModel.vote(on: post, upvote: true)
        #expect(voteUseCase.upvotePostCallCount == 1)

        voteUseCase.shouldThrow = true
        await #expect(throws: StubError.self) {
            try await viewModel.vote(on: post, upvote: true)
        }
        #expect(voteUseCase.upvotePostCallCount == 2)
    }

    @MainActor
    @Test("Show thumbnails follows settings changes via notifications")
    func showThumbnailsSyncsWithSettings() async throws {
        let postUseCase = StubPostUseCase()
        let voteUseCase = StubVoteUseCase()
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true)
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: voteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: bookmarksController
        )

        #expect(viewModel.showThumbnails == true)

        settingsUseCase.showThumbnails = false
        try await Task.sleep(for: .milliseconds(10))

        #expect(viewModel.showThumbnails == false)
    }

    @MainActor
    @Test("Initializes with stored feed category when remember setting enabled")
    func initializesWithStoredFeedCategory() async {
        let postUseCase = StubPostUseCase()
        let voteUseCase = StubVoteUseCase()
        let settingsUseCase = StubSettingsUseCase(
            showThumbnails: true,
            rememberFeedCategory: true,
            lastFeedCategory: .ask
        )
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: voteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )

        #expect(viewModel.postType == .ask)
    }

    @MainActor
    @Test("Changing post type persists when remember setting enabled")
    func changePostTypePersistsWhenRememberEnabled() async {
        let postUseCase = StubPostUseCase()
        let voteUseCase = StubVoteUseCase()
        let settingsUseCase = StubSettingsUseCase(
            showThumbnails: true,
            rememberFeedCategory: true,
            lastFeedCategory: .news
        )
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase())
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: voteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )

        await viewModel.changePostType(.jobs)
        #expect(settingsUseCase.lastFeedCategory == .jobs)
    }

    @MainActor
    @Test("Bookmarks belong to Library and cannot replace the remembered feed")
    func separateLibraryAndFeed() async {
        let settings = StubSettingsUseCase(
            showThumbnails: true, rememberFeedCategory: true, lastFeedCategory: .bookmarks
        )
        let feed = FeedViewModel(postUseCase: StubPostUseCase(), settingsUseCase: settings)
        #expect(feed.postType == .news)
        await feed.changePostType(.pool)
        let library = FeedViewModel(
            postUseCase: StubPostUseCase(), settingsUseCase: settings,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase(posts: [SampleData.post(id: 9)])),
            library: true
        )
        await library.loadFeed()
        #expect(library.posts.map(\.id) == [9])
        #expect(feed.postType == .pool)
        #expect(settings.lastFeedCategory == .pool)
        #expect(FeedViewModel(settingsUseCase: settings).postType == .pool)
    }

    @MainActor
    @Test("Bookmarks post type loads stored posts")
    func bookmarksCategoryLoadsStoredPosts() async {
        let postUseCase = StubPostUseCase()
        let voteUseCase = StubVoteUseCase()
        var bookmarkedPost = SampleData.post(id: 99)
        bookmarkedPost.isBookmarked = true
        let bookmarksUseCase = StubBookmarksUseCase(posts: [bookmarkedPost])
        let bookmarksController = BookmarksController(bookmarksUseCase: bookmarksUseCase)
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: voteUseCase,
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase,
            library: true
        )

        await viewModel.loadFeed()

        #expect(viewModel.postType == .bookmarks)
        #expect(viewModel.posts.count == 1)
        #expect(viewModel.posts.first?.id == 99)
        #expect(viewModel.posts.first?.isBookmarked == true)
    }

    @MainActor
    @Test("Toggling bookmark updates post state")
    func togglingBookmarkUpdatesPostState() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 5)]))
        let bookmarksUseCase = StubBookmarksUseCase()
        let bookmarksController = BookmarksController(bookmarksUseCase: bookmarksUseCase)
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )

        await viewModel.loadFeed()
        #expect(viewModel.posts.first?.isBookmarked == false)

        let didBookmark = await viewModel.toggleBookmark(for: viewModel.posts[0])
        #expect(didBookmark == true)
        #expect(viewModel.posts.first?.isBookmarked == true)

        let didRemove = await viewModel.toggleBookmark(for: viewModel.posts[0])
        #expect(didRemove == false)
        #expect(viewModel.posts.first?.isBookmarked == false)
    }

    @MainActor
    @Test("Bookmark notifications propagate to feed")
    func bookmarkNotificationsPropagateToFeed() async throws {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 12)]))
        let bookmarksUseCase = StubBookmarksUseCase()
        let bookmarksController = BookmarksController(bookmarksUseCase: bookmarksUseCase)
        let searchUseCase = StubSearchUseCase()

        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: bookmarksController,
            searchUseCase: searchUseCase
        )

        await viewModel.loadFeed()
        #expect(viewModel.posts.first?.isBookmarked == false)

        _ = await bookmarksController.toggle(post: viewModel.posts[0])
        try await Task.sleep(for: .milliseconds(20))

        #expect(viewModel.posts.first?.isBookmarked == true)
    }

    @MainActor
    @Test("Read status annotates loaded posts")
    func readStatusAnnotatesLoadedPosts() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 12), SampleData.post(id: 13)]))
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [12])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()

        #expect(viewModel.posts.first(where: { $0.id == 12 })?.isRead == true)
        #expect(viewModel.posts.first(where: { $0.id == 13 })?.isRead == false)
    }

    @MainActor
    @Test("Marking post read updates loaded post state and records history")
    func markingPostReadUpdatesState() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 21)]))
        let readStatusUseCase = StubReadStatusUseCase()
        let historyUseCase = StubHistoryUseCase()
        let historyController = HistoryController(historyUseCase: historyUseCase)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase(),
            historyController: historyController
        )

        await viewModel.loadFeed()
        viewModel.markPostRead(viewModel.posts[0])
        #expect(await readStatusUseCase.waitUntilMarkedRead(21), "Expected post 21 to be marked read")
        #expect(await historyUseCase.waitUntilRecorded(21), "Expected post 21 to be recorded in history")

        #expect(viewModel.posts.first?.isRead == true)
        #expect(await readStatusUseCase.readPostIDs().contains(21))
        let recorded = await historyUseCase.recordedPosts()
        #expect(recorded.map(\.id) == [21])
        #expect(recorded.first?.title == viewModel.posts[0].title)
    }

    @MainActor
    @Test("Dim read posts follows settings changes via notifications")
    func dimReadPostsSyncsWithSettings() async throws {
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, dimReadPosts: true)
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: StubReadStatusUseCase()),
            searchUseCase: StubSearchUseCase()
        )

        #expect(viewModel.dimReadPosts == true)

        settingsUseCase.dimReadPosts = false
        try await Task.sleep(for: .milliseconds(10))

        #expect(viewModel.dimReadPosts == false)
    }

    @MainActor
    @Test("Loading next search page appends unique results")
    func loadingNextSearchPageAppendsUniqueResults() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1), SampleData.post(id: 2)], page: 0, totalPages: 2)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 2), SampleData.post(id: 3)], page: 1, totalPages: 2)
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        await viewModel.loadNextSearchPage()
        #expect(await waitForSearchCompletion(of: viewModel))

        #expect(viewModel.searchResults.map(\.id) == [1, 2, 3])
        #expect(viewModel.searchPage == 1)
        #expect(viewModel.canLoadMoreSearchResults == false)
        #expect(searchUseCase.receivedRequests.map(\.page) == [0, 1])
    }

    @MainActor
    @Test("Search final page disables loading more")
    func searchFinalPageDisablesLoadingMore() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 1)
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))

        #expect(viewModel.canLoadMoreSearchResults == false)
    }

    @MainActor
    @Test("Changing search filters resets results and page")
    func changingSearchFiltersResetsResultsAndPage() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 2)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 2)], page: 1, totalPages: 2)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 9)], page: 0, totalPages: 1)
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        await viewModel.loadNextSearchPage()
        #expect(await waitForSearchCompletion(of: viewModel))
        viewModel.updateSearchSort(.recent)
        #expect(viewModel.searchResults.isEmpty)
        #expect(viewModel.searchPage == 0)
        #expect(await waitForSearchCompletion(of: viewModel))

        #expect(viewModel.searchResults.map(\.id) == [9])
        #expect(searchUseCase.receivedRequests.map(\.sort) == [.popular, .popular, .recent])
        #expect(searchUseCase.receivedRequests.map(\.page) == [0, 1, 0])
    }

    @MainActor
    @Test("Blank search query clears search state")
    func blankSearchQueryClearsSearchState() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 2)
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        viewModel.updateSearchQuery("   ")

        #expect(viewModel.hasActiveSearch == false)
        #expect(viewModel.searchResults.isEmpty)
        #expect(viewModel.canLoadMoreSearchResults == false)
        #expect(viewModel.isSearchInProgress == false)
        #expect(viewModel.isLoadingMoreSearchResults == false)
    }

    @MainActor
    @Test("First page search error clears results")
    func firstPageSearchErrorClearsResults() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 1)
        searchUseCase.enqueue(.failure(StubError.network))
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        viewModel.updateSearchQuery("kotlin")
        #expect(await waitForSearchCompletion(of: viewModel))

        #expect(viewModel.searchResults.isEmpty)
        #expect(viewModel.searchError is StubError)
    }

    @MainActor
    @Test("Next page search error preserves existing results")
    func nextPageSearchErrorPreservesExistingResults() async throws {
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 2)
        searchUseCase.enqueue(.failure(StubError.network))
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        await viewModel.loadNextSearchPage()
        #expect(await waitForSearchCompletion(of: viewModel))

        #expect(viewModel.searchResults.map(\.id) == [1])
        #expect(viewModel.searchError is StubError)
        #expect(viewModel.isLoadingMoreSearchResults == false)
    }
}

@MainActor
private func waitForSearchCompletion(of viewModel: FeedViewModel, timeout: TimeInterval = 1, pollInterval: TimeInterval = 0.01) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while (viewModel.isSearchInProgress || viewModel.isLoadingMoreSearchResults) && Date() < deadline {
        let nanos = UInt64(pollInterval * 1_000_000_000)
        try? await Task.sleep(for: .nanoseconds(nanos))
    }
    return viewModel.isSearchInProgress == false && viewModel.isLoadingMoreSearchResults == false
}

// MARK: - Test Doubles

private enum StubError: Error {
    case network
}

private final class StubPostUseCase: PostUseCase, @unchecked Sendable {
    private var responses: [Result<[Post], Error>] = []
    var beforeResponse: (@Sendable (PostType, Int?) async -> Void)?
    private(set) var requestedTypes: [PostType] = []
    private(set) var requestedPages: [Int] = []

    func enqueue(_ result: Result<[Post], Error>) {
        responses.append(result)
    }

    func getPosts(type: PostType, page: Int, nextId: Int?) async throws -> [Post] {
        requestedTypes.append(type)
        requestedPages.append(page)
        guard !responses.isEmpty else { return [] }
        let result = responses.removeFirst()
        await beforeResponse?(type, nextId)
        switch result {
        case let .success(posts):
            return posts
        case let .failure(error):
            throw error
        }
    }

    func getPost(id _: Int) async throws -> Post {
        throw StubError.network
    }
}

private final class StubVoteUseCase: VoteUseCase, @unchecked Sendable {
    var upvotePostCallCount = 0
    var shouldThrow = false

    func upvote(post _: Post) async throws {
        upvotePostCallCount += 1
        if shouldThrow { throw StubError.network }
    }

    func upvote(comment _: Domain.Comment, for _: Post) async throws {
        if shouldThrow { throw StubError.network }
    }

    func unvote(post _: Post) async throws {
        if shouldThrow { throw StubError.network }
    }

    func unvote(comment _: Domain.Comment, for _: Post) async throws {
        if shouldThrow { throw StubError.network }
    }
}

private final class StubBookmarksUseCase: BookmarksUseCase, @unchecked Sendable {
    private var posts: [Post]

    init(posts: [Post] = []) {
        self.posts = posts.map { post in
            var mutablePost = post
            mutablePost.isBookmarked = true
            return mutablePost
        }
    }

    func bookmarkedIDs() async -> Set<Int> {
        Set(posts.map(\.id))
    }

    func bookmarkedPosts() async -> [Post] {
        posts
    }

    @discardableResult
    func toggleBookmark(post: Post) async throws -> Bool {
        if let index = posts.firstIndex(where: { $0.id == post.id }) {
            posts.remove(at: index)
            return false
        } else {
            var mutablePost = post
            mutablePost.isBookmarked = true
            posts.insert(mutablePost, at: 0)
            return true
        }
    }
}

private actor StubReadStatusUseCase: ReadStatusUseCase {
    private var readIDs: Set<Int>

    init(readIDs: Set<Int> = []) {
        self.readIDs = readIDs
    }

    func readPostIDs() async -> Set<Int> {
        readIDs
    }

    func markPostRead(id: Int) async {
        readIDs.insert(id)
    }

    func waitUntilMarkedRead(_ id: Int, timeout: Duration = .seconds(2)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !readIDs.contains(id) {
            if ContinuousClock.now >= deadline || Task.isCancelled {
                return false
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }
}

private final class StubHistoryUseCase: HistoryUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var posts: [Post] = []

    func historyItems() async -> [HistoryItem] {
        lock.withLock {
            posts.map { HistoryItem(post: $0, openedAt: Date(timeIntervalSince1970: 1)) }
        }
    }

    func recordVisit(post: Post) async {
        lock.withLock {
            posts.removeAll { $0.id == post.id }
            posts.insert(post, at: 0)
        }
    }

    func removeHistory(id: Int) async {
        lock.withLock { posts.removeAll { $0.id == id } }
    }

    func clearHistory() async {
        lock.withLock { posts.removeAll() }
    }

    func recordedPosts() async -> [Post] {
        lock.withLock { posts }
    }

    func waitUntilRecorded(_ id: Int, timeout: Duration = .seconds(2)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !lock.withLock({ posts.contains { $0.id == id } }) {
            if ContinuousClock.now >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }
}

private final class StubSearchUseCase: SearchUseCase, @unchecked Sendable {
    var nextResults: [Post] = []
    var receivedQueries: [String] = []
    var receivedRequests: [SearchRequest] = []
    var shouldThrow = false
    private var responses: [Result<SearchResultsPage, Error>] = []

    func enqueue(_ result: Result<SearchResultsPage, Error>) {
        responses.append(result)
    }

    func enqueuePage(posts: [Post], page: Int, totalPages: Int, totalResults: Int? = nil) {
        responses.append(.success(SearchResultsPage(
            posts: posts,
            page: page,
            totalPages: totalPages,
            totalResults: totalResults ?? posts.count,
            hasMore: page + 1 < totalPages
        )))
    }

    func searchPosts(
        query: String,
        author _: String?,
        sort: SearchSort,
        dateRange: SearchDateRange,
        page: Int,
        hitsPerPage: Int
    ) async throws -> SearchResultsPage {
        receivedQueries.append(query)
        receivedRequests.append(SearchRequest(
            query: query,
            sort: sort,
            dateRange: dateRange,
            page: page,
            hitsPerPage: hitsPerPage
        ))
        if shouldThrow { throw StubError.network }
        if !responses.isEmpty {
            let result = responses.removeFirst()
            switch result {
            case let .success(page):
                return page
            case let .failure(error):
                throw error
            }
        }
        return SearchResultsPage(
            posts: nextResults,
            page: page,
            totalPages: 1,
            totalResults: nextResults.count,
            hasMore: false
        )
    }
}

private struct SearchRequest {
    let query: String
    let sort: SearchSort
    let dateRange: SearchDateRange
    let page: Int
    let hitsPerPage: Int
}

private final class StubSettingsUseCase: SettingsUseCase, @unchecked Sendable {
    var safariReaderMode: Bool = false
    var linkBrowserMode: LinkBrowserMode = .inAppBrowser
    private var storedShowThumbnails: Bool
    private var storedRememberFeedCategory: Bool
    private var storedLastFeedCategory: PostType?
    var textSize: TextSize = .medium
    var tapToOpen: TapToOpen = .comments
    var compactFeedDesign: Bool = false
    private var storedDimReadPosts: Bool
    var swipeCollapseThreads: Bool = true
    var showNextCommentButton: Bool = true

    init(
        showThumbnails: Bool,
        rememberFeedCategory: Bool = false,
        lastFeedCategory: PostType? = nil,
        dimReadPosts: Bool = true
    ) {
        storedShowThumbnails = showThumbnails
        storedRememberFeedCategory = rememberFeedCategory
        storedLastFeedCategory = lastFeedCategory
        storedDimReadPosts = dimReadPosts
    }

    var showThumbnails: Bool {
        get { storedShowThumbnails }
        set {
            storedShowThumbnails = newValue
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    var rememberFeedCategory: Bool {
        get { storedRememberFeedCategory }
        set {
            storedRememberFeedCategory = newValue
            if !newValue {
                storedLastFeedCategory = nil
            }
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    var lastFeedCategory: PostType? {
        get { storedLastFeedCategory }
        set {
            storedLastFeedCategory = newValue
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    var dimReadPosts: Bool {
        get { storedDimReadPosts }
        set {
            storedDimReadPosts = newValue
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    func clearCache() async {}

    func cacheUsageBytes() async -> Int64 { 0 }
}

private enum SampleData {
    static func post(id: Int, type: PostType = .news) -> Post {
        Post(
            id: id,
            url: URL(string: "https://example.com/\(id)")!,
            title: "Post \(id)",
            age: "1 hour ago",
            commentsCount: 10,
            by: "user\(id)",
            score: 100,
            postType: type,
            upvoted: false
        )
    }
}

extension FeedViewModelTests {
    @MainActor
    @Test("Generic bookmark refresh annotates both current feed and search results")
    func genericBookmarkRefreshAnnotatesFeedAndSearch() async throws {
        let useCase = StubBookmarksUseCase()
        let posts = StubPostUseCase()
        posts.enqueue(.success([SampleData.post(id: 1)]))
        let viewModel = FeedViewModel(postUseCase: posts, voteUseCase: StubVoteUseCase(), bookmarksController: BookmarksController(bookmarksUseCase: useCase))
        await viewModel.loadFeed()
        viewModel.searchResults = [SampleData.post(id: 1)]
        _ = try await useCase.toggleBookmark(post: SampleData.post(id: 1))
        await viewModel.refreshBookmarkAnnotations()
        #expect(viewModel.posts.first?.isBookmarked == true)
        #expect(viewModel.searchResults.first?.isBookmarked == true)
        _ = try await useCase.toggleBookmark(post: SampleData.post(id: 1))
        await viewModel.refreshBookmarkAnnotations()
        #expect(viewModel.posts.first?.isBookmarked == false)
        #expect(viewModel.searchResults.first?.isBookmarked == false)
    }

    @MainActor
    @Test("Tap-to-Open opens articles only for external URLs and routes discussions directly")
    func openPostRoutesAccordingToBrowserPreferenceAndURL() async {
        let settings = StubSettingsUseCase(showThumbnails: true)
        settings.tapToOpen = .article
        settings.linkBrowserMode = .customBrowser
        let readUseCase = StubReadStatusUseCase()
        let historyUseCase = StubHistoryUseCase()
        let viewModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settings,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readUseCase),
            searchUseCase: StubSearchUseCase(),
            historyController: HistoryController(historyUseCase: historyUseCase)
        )
        let externalPost = SampleData.post(id: 10)
        let textPost = Post(
            id: 11,
            url: URL(string: "https://news.ycombinator.com/item?id=11")!,
            title: "Ask HN: Testing",
            age: "1h",
            commentsCount: 5,
            by: "author",
            score: 12,
            postType: .ask,
            upvoted: false
        )

        #expect(viewModel.opensArticle(for: externalPost) == true)
        #expect(viewModel.opensArticle(for: textPost) == false)

        let navigation = RecordingNavigationStore()
        viewModel.openPost(textPost, presentation: .collapsedBrowser, in: navigation, isSidebar: false)
        #expect(navigation.shownPosts.map(\.id) == [11])
        #expect(navigation.shownLinks.isEmpty)

        viewModel.openPost(externalPost, presentation: .collapsedBrowser, in: navigation, isSidebar: false)
        #expect(navigation.shownLinks.count == 1)
        #expect(navigation.shownLinks.first?.post.id == 10)
        #expect(navigation.shownLinks.first?.presentation == .collapsedBrowser)

        // In sidebar mode with custom browser, expandedComments opens comments directly.
        viewModel.openPost(externalPost, presentation: .expandedComments, in: navigation, isSidebar: true)
        #expect(navigation.shownPosts.map(\.id) == [11, 10])

        // In-App Browser routes external article links through primary context when accepted.
        settings.linkBrowserMode = .inAppBrowser
        navigation.primaryContextHandlesURLs = true
        viewModel.openPost(externalPost, presentation: .collapsedBrowser, in: navigation, isSidebar: true)
        #expect(navigation.openedPrimaryURLs == [externalPost.url])

        #expect(await readUseCase.waitUntilMarkedRead(11), "Expected text post 11 to be marked read")
        #expect(await readUseCase.waitUntilMarkedRead(10), "Expected external post 10 to be marked read")
        #expect(await readUseCase.readPostIDs() == [10, 11])
        #expect(await historyUseCase.waitUntilRecorded(10), "Expected opened posts to be recorded in history")
        #expect(await historyUseCase.waitUntilRecorded(11), "Expected opened posts to be recorded in history")
        let recordedIDs = await historyUseCase.recordedPosts().map(\.id)
        #expect(Set(recordedIDs) == [10, 11])
    }
}

@MainActor
private final class RecordingNavigationStore: NavigationStoreProtocol {
    var selectedPost: Post?
    var selectedPostId: Int?
    var selectedPostType: PostType = .news
    var showingLogin = false
    var showingSettings = false
    var shownPosts: [Post] = []
    var shownLinks: [(post: Post, presentation: PostLinkPresentation)] = []
    var openedPrimaryURLs: [URL] = []
    var primaryContextHandlesURLs = false

    func showPost(_ post: Post) {
        selectedPost = post
        selectedPostId = post.id
        shownPosts.append(post)
    }

    func showPost(withId id: Int) {
        selectedPostId = id
    }

    func showPostLink(_ post: Post, presentation: PostLinkPresentation) {
        selectedPost = post
        selectedPostId = post.id
        shownLinks.append((post, presentation))
    }

    func showLogin() { showingLogin = true }
    func showSettings() { showingSettings = true }
    func selectPostType(_ type: PostType) { selectedPostType = type }
    func clearSelection() { selectedPost = nil; selectedPostId = nil }
    func showProfile(_: String, fromFeed _: Bool) {}
    func openURLInPrimaryContext(_ url: URL, pushOntoDetailStack _: Bool) -> Bool {
        if primaryContextHandlesURLs {
            openedPrimaryURLs.append(url)
            return true
        }
        return false
    }
    func commentScrollAnchor(for _: Int) -> Int? { nil }
    func setCommentScrollAnchor(_: Int?, for _: Int) {}
}
