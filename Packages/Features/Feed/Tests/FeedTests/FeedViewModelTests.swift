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
    @Test("Bookmarks cannot replace the remembered feed")
    func separateBookmarksAndFeed() async {
        let settings = StubSettingsUseCase(
            showThumbnails: true, rememberFeedCategory: true, lastFeedCategory: .bookmarks
        )
        let feed = FeedViewModel(postUseCase: StubPostUseCase(), settingsUseCase: settings)
        #expect(feed.postType == .news)
        await feed.changePostType(.pool)
        let bookmarks = FeedViewModel(
            postUseCase: StubPostUseCase(), settingsUseCase: settings,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase(posts: [SampleData.post(id: 9)])),
            bookmarksOnly: true
        )
        await bookmarks.loadFeed()
        #expect(bookmarks.posts.map(\.id) == [9])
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
            bookmarksOnly: true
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
    @Test("Read posts display follows settings changes via notifications")
    func readPostsDisplaySyncsWithSettings() async throws {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1), SampleData.post(id: 2)]))
        postUseCase.enqueue(.success([SampleData.post(id: 1), SampleData.post(id: 2)]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .dim)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [1])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()
        #expect(viewModel.readPostsDisplay == .dim)
        #expect(viewModel.dimsReadPosts == true)
        #expect(viewModel.posts.map(\.id) == [1, 2])

        // Switching Dim -> Show updates dimming without reloading the feed.
        settingsUseCase.readPostsDisplay = .show
        try await Task.sleep(for: .milliseconds(20))
        #expect(viewModel.readPostsDisplay == .show)
        #expect(viewModel.dimsReadPosts == false)
        #expect(postUseCase.requestedPages == [1])

        // Switching Show -> Hide reloads the feed and hides read posts.
        settingsUseCase.readPostsDisplay = .hide
        try await Task.sleep(for: .milliseconds(50))
        #expect(viewModel.readPostsDisplay == .hide)
        #expect(viewModel.dimsReadPosts == true)
        #expect(viewModel.posts.map(\.id) == [2])
        #expect(postUseCase.requestedPages == [1, 1])
    }

    @MainActor
    @Test("Hide mode keeps newly read story in place while reading and hides it on refresh")
    func hideReadPostsKeepsNewlyReadStoryUntilRefresh() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1), SampleData.post(id: 2), SampleData.post(id: 3)]))
        postUseCase.enqueue(.success([SampleData.post(id: 1), SampleData.post(id: 2), SampleData.post(id: 3)]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [1])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()
        #expect(viewModel.posts.map(\.id) == [2, 3])

        // Opening story 2 marks it read in place without removing it from the list.
        viewModel.markPostRead(viewModel.posts[0])
        #expect(await readStatusUseCase.waitUntilMarkedRead(2))
        #expect(viewModel.posts.map(\.id) == [2, 3])
        #expect(viewModel.posts.first?.isRead == true)
        #expect(viewModel.dimsReadPosts == true)

        // Refreshing applies hiding to newly read story 2.
        await viewModel.refreshFeed()
        #expect(viewModel.posts.map(\.id) == [3])
    }

    @MainActor
    @Test("Hide mode advances up to five pages and shows All Caught Up with Show Read Posts")
    func hideReadPostsAdvancesUpToFivePagesAndRevealsOnDemand() async {
        let postUseCase = StubPostUseCase()
        for page in 1 ... 6 {
            postUseCase.enqueue(.success([SampleData.post(id: page * 100)]))
        }
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [100, 200, 300, 400, 500, 600])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()

        #expect(postUseCase.requestedPages == [1, 2, 3, 4, 5])
        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.isAllCaughtUp == true)

        // Repeated loadFeed() calls must not refetch while already caught up.
        await viewModel.loadFeed()
        #expect(postUseCase.requestedPages == [1, 2, 3, 4, 5])

        // Tapping Show Read Posts reveals the loaded read stories dimmed, without changing the Hide setting.
        viewModel.showReadPosts()
        #expect(viewModel.isAllCaughtUp == false)
        #expect(viewModel.posts.map(\.id) == [100, 200, 300, 400, 500])
        #expect(viewModel.posts.allSatisfy { $0.isRead })
        #expect(settingsUseCase.readPostsDisplay == .hide)

        // Scrolling past revealed posts continues from page 6 and includes read stories for this view.
        await viewModel.loadNextPage()
        #expect(postUseCase.requestedPages == [1, 2, 3, 4, 5, 6])
        #expect(viewModel.posts.map(\.id) == [100, 200, 300, 400, 500, 600])

        // Pull to refresh restores hiding.
        postUseCase.enqueue(.success([SampleData.post(id: 100)]))
        postUseCase.enqueue(.success([]))
        await viewModel.refreshFeed()
        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.isAllCaughtUp == true)
    }

    @MainActor
    @Test("Hide mode keeps raw cursor independent of visible rows for New, Jobs, and Pool", arguments: [PostType.newest, PostType.jobs, PostType.pool])
    func hideReadPostsUsesRawCursorForCursorFeeds(postType: PostType) async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 300, type: postType), SampleData.post(id: 299, type: postType)]))
        postUseCase.enqueue(.success([SampleData.post(id: 299, type: postType), SampleData.post(id: 298, type: postType)]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [299])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.changePostType(postType)
        #expect(viewModel.posts.map(\.id) == [300])

        await viewModel.loadNextPage()
        #expect(postUseCase.requestedNextIDs == [nil, 299])
        #expect(viewModel.posts.map(\.id) == [300, 298])
    }

    @MainActor
    @Test("Hide mode auto-advances across an all-read cursor first page")
    func hideReadPostsAutoAdvancesCursorFirstPage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 50, type: .newest), SampleData.post(id: 49, type: .newest)]))
        postUseCase.enqueue(.success([SampleData.post(id: 49, type: .newest), SampleData.post(id: 48, type: .newest)]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [50, 49])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.changePostType(.newest)

        #expect(postUseCase.requestedNextIDs == [nil, 49])
        #expect(viewModel.posts.map(\.id) == [48])
        #expect(viewModel.isAllCaughtUp == false)
    }

    @MainActor
    @Test("Initial load error during auto-advance surfaces error instead of All Caught Up")
    func initialLoadErrorMidAutoAdvanceSurfacesError() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.failure(StubError.network))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [1])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()

        #expect(viewModel.error is StubError)
        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.isAllCaughtUp == false)
    }

    @MainActor
    @Test("Next page error mid-auto-advance commits prior page and retries failed page")
    func nextPageErrorMidAutoAdvanceRetriesFailedPage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.success([SampleData.post(id: 2)]))
        postUseCase.enqueue(.failure(StubError.network))
        postUseCase.enqueue(.success([SampleData.post(id: 3)]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [2])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()
        await viewModel.loadNextPage()
        #expect(viewModel.paginationError is StubError)
        #expect(viewModel.posts.map(\.id) == [1])

        await viewModel.loadNextPage()
        #expect(postUseCase.requestedPages == [1, 2, 3, 3])
        #expect(viewModel.posts.map(\.id) == [1, 3])
        #expect(viewModel.paginationError == nil)
    }

    @MainActor
    @Test("Empty server feed is not treated as All Caught Up")
    func trulyEmptyFeedIsNotAllCaughtUp() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([]))
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: StubReadStatusUseCase()),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.loadFeed()

        #expect(viewModel.posts.isEmpty)
        #expect(viewModel.isAllCaughtUp == false)
    }

    @MainActor
    @Test("Bookmarks and Search keep read posts visible and dimmed when Hide is selected")
    func bookmarksAndSearchNeverHideReadPosts() async {
        var bookmarked = SampleData.post(id: 77)
        bookmarked.isBookmarked = true
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide)
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [77, 88])
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 88)], page: 0, totalPages: 1)

        let libraryModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase(posts: [bookmarked])),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: searchUseCase,
            bookmarksOnly: true
        )
        await libraryModel.loadFeed()
        #expect(libraryModel.posts.map(\.id) == [77])
        #expect(libraryModel.posts.first?.isRead == true)
        #expect(libraryModel.dimsReadPosts == true)
        #expect(libraryModel.isAllCaughtUp == false)

        let searchModel = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: searchUseCase
        )
        searchModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: searchModel))
        #expect(searchModel.searchResults.map(\.id) == [88])
        #expect(searchModel.searchResults.first?.isRead == true)
        #expect(searchModel.dimsReadPosts == true)
    }

    @MainActor
    @Test("Best skips read and filtered stories and stops at the last Algolia page")
    func filteredBestPages() async {
        let search = StubSearchUseCase()
        search.enqueuePage(posts: [SampleData.post(id: 1), SampleData.post(id: 2)], page: 0, totalPages: 2)
        search.enqueuePage(posts: [SampleData.post(id: 3)], page: 1, totalPages: 2)
        search.enqueuePage(posts: [SampleData.post(id: 2)], page: 0, totalPages: 1)
        let filters = StoryFiltersController(
            storyFiltersUseCase: InMemoryStoryFiltersUseCase(filters: StoryFilters(phrases: ["Post 2"])),
            notificationCenter: NotificationCenter()
        )
        let model = FeedViewModel(
            postUseCase: StubPostUseCase(),
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true, readPostsDisplay: .hide),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            readStatusController: ReadStatusController(readStatusUseCase: StubReadStatusUseCase(readIDs: [1])),
            storyFiltersController: filters,
            searchUseCase: search
        )

        await model.changePostType(.best)
        await model.changeBestRange(.month)
        #expect(model.posts.map(\.id) == [3])
        await model.loadNextPage()
        #expect(search.receivedRequests.map(\.page) == [0, 1])
        await model.changeBestRange(.year)
        #expect(model.posts.isEmpty)
        #expect(model.isAllFilteredOut)
        #expect(!model.isAllCaughtUp)
        #expect(search.receivedRequests.map(\.page) == [0, 1, 0])
    }

    @MainActor
    @Test("A filter added while Best loads also applies to the page in flight")
    func filterChangesDuringBestLoad() async {
        let search = StubSearchUseCase()
        search.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 2)
        search.enqueuePage(posts: [SampleData.post(id: 2)], page: 1, totalPages: 2)
        let filters = StoryFiltersController(
            storyFiltersUseCase: InMemoryStoryFiltersUseCase(), notificationCenter: NotificationCenter()
        )
        let model = FeedViewModel(
            postUseCase: StubPostUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            storyFiltersController: filters,
            searchUseCase: search
        )
        await model.changePostType(.best)
        search.beforeResponse = { request in
            if request.page == 0 { _ = try? await filters.addPhrase("Post 1") }
        }

        await model.changeBestRange(.month)

        #expect(model.posts.map(\.id) == [2])
        #expect(search.receivedRequests.map(\.page) == [0, 1])
    }

    @MainActor
    @Test("A paging error keeps previously fetched hidden rows available when a filter is removed")
    func filteredPageSurvivesFailedBackfill() async throws {
        let posts = StubPostUseCase()
        posts.enqueue(.success([SampleData.post(id: 1)]))
        posts.enqueue(.success([SampleData.post(id: 2)]))
        posts.enqueue(.failure(StubError.network))
        posts.enqueue(.success([SampleData.post(id: 3)]))
        let filters = StoryFiltersController(
            storyFiltersUseCase: InMemoryStoryFiltersUseCase(filters: StoryFilters(phrases: ["Post 2"])),
            notificationCenter: NotificationCenter()
        )
        let model = FeedViewModel(
            postUseCase: posts, settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            storyFiltersController: filters
        )
        await model.loadFeed()
        await model.loadNextPage()
        #expect(model.paginationError is StubError)
        try await filters.removePhrase("Post 2")
        await Task.yield()
        await model.loadNextPage()

        #expect(posts.requestedPages == [1, 2, 3, 3])
        #expect(model.posts.map(\.id) == [1, 2, 3])
    }

    @MainActor
    @Test("A failed refresh preserves the paging cursor for the rows still on screen")
    func failedRefreshKeepsExistingPage() async {
        let posts = StubPostUseCase()
        posts.enqueue(.success([SampleData.post(id: 1)]))
        posts.enqueue(.failure(StubError.network))
        posts.enqueue(.success([SampleData.post(id: 2)]))
        let model = FeedViewModel(postUseCase: posts, settingsUseCase: StubSettingsUseCase(showThumbnails: true))
        await model.loadFeed()
        await model.refreshFeed()
        #expect(model.error is StubError)
        await model.loadNextPage()
        #expect(posts.requestedPages == [1, 1, 2])
        #expect(model.posts.map(\.id) == [1, 2])
    }

    @MainActor
    @Test("Undo during automatic paging keeps the restored stories when the next page arrives")
    func undoWhileFillingEmptyFeed() async throws {
        let posts = StubPostUseCase()
        posts.enqueue(.success([SampleData.post(id: 1)]))
        posts.enqueue(.success([SampleData.post(id: 2)]))
        let filters = StoryFiltersController(
            storyFiltersUseCase: InMemoryStoryFiltersUseCase(), notificationCenter: NotificationCenter()
        )
        let model = FeedViewModel(
            postUseCase: posts, settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            storyFiltersController: filters
        )
        await model.loadFeed()
        posts.beforeResponse = { [weak model] _, _ in
            _ = await model?.unhideDomain("example.com")
        }
        #expect(await model.hideDomain("example.com"))
        let deadline = ContinuousClock.now + .seconds(2)
        while (!filters.filters.isEmpty || model.isLoadingMore), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.posts.map(\.id) == [1, 2])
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

    @MainActor
    @Test("Best default keeps the existing list and each range uses its source")
    func bestRangesLoadFromExpectedSources() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.success([SampleData.post(id: 20)]))
        postUseCase.enqueue(.success([SampleData.post(id: 22)]))
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 30)], page: 0, totalPages: 2)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 31)], page: 0, totalPages: 1)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )

        await viewModel.changePostType(.best)
        #expect(viewModel.bestRange == .default)
        #expect(viewModel.posts.map(\.id) == [1])
        #expect(postUseCase.requestedTypes == [.best])
        #expect(postUseCase.requestedBestRanges.isEmpty)

        await viewModel.changeBestRange(.day)
        #expect(viewModel.bestRange == .day)
        #expect(viewModel.posts.map(\.id) == [20])
        #expect(postUseCase.requestedBestRanges == [.day])
        #expect(postUseCase.requestedBestPages == [1])

        // Choosing the active range must not clear or refetch the list.
        await viewModel.changeBestRange(.day)
        #expect(viewModel.posts.map(\.id) == [20])
        #expect(postUseCase.requestedBestRanges == [.day])

        await viewModel.changeBestRange(.week)
        #expect(viewModel.bestRange == .week)
        #expect(viewModel.posts.map(\.id) == [22])
        #expect(postUseCase.requestedBestRanges == [.day, .week])
        #expect(postUseCase.requestedBestPages == [1, 1])

        await viewModel.changeBestRange(.month)
        #expect(viewModel.bestRange == .month)
        #expect(viewModel.posts.map(\.id) == [30])
        await viewModel.changeBestRange(.year)
        #expect(viewModel.bestRange == .year)
        #expect(viewModel.posts.map(\.id) == [31])

        let rangeRequests = searchUseCase.receivedRequests.filter { $0.query.isEmpty }
        #expect(rangeRequests.map(\.author) == [nil, nil])
        #expect(rangeRequests.map(\.sort) == [.popular, .popular])
        #expect(rangeRequests.map(\.dateRange) == [.pastMonth, .pastYear])
        #expect(rangeRequests.map(\.page) == [0, 0])
        #expect(rangeRequests.map(\.hitsPerPage) == [20, 20])
    }

    @MainActor
    @Test("Changing range discards a next page still loading from the old range")
    func rangeChangeDiscardsStaleNextPage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.success([SampleData.post(id: 10), SampleData.post(id: 11)]))
        postUseCase.enqueue(.success([SampleData.post(id: 12)]))
        postUseCase.enqueue(.success([SampleData.post(id: 20)]))
        postUseCase.enqueue(.success([SampleData.post(id: 21)]))
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: StubSearchUseCase()
        )
        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.day)
        postUseCase.beforeBestResponse = { [weak viewModel] range, page in
            if range == .day, page == 2 {
                await viewModel?.changeBestRange(.week)
            }
        }

        await viewModel.loadNextPage()

        #expect(viewModel.bestRange == .week)
        #expect(viewModel.posts.map(\.id) == [20])
        #expect(viewModel.isLoadingMore == false)
        #expect(viewModel.paginationError == nil)

        postUseCase.beforeBestResponse = nil
        await viewModel.loadNextPage()
        #expect(viewModel.posts.map(\.id) == [20, 21])
        #expect(postUseCase.requestedBestPages == [1, 2, 1, 2])
    }

    @MainActor
    @Test("Changing range discards a first page still loading from the old range")
    func rangeChangeDiscardsStaleFirstPage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.success([SampleData.post(id: 10)]))
        postUseCase.enqueue(.success([SampleData.post(id: 20)]))
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: StubSearchUseCase()
        )
        await viewModel.changePostType(.best)
        postUseCase.beforeBestResponse = { [weak viewModel] range, page in
            if range == .day, page == 1 {
                await viewModel?.changeBestRange(.week)
            }
        }

        await viewModel.changeBestRange(.day)

        #expect(viewModel.bestRange == .week)
        #expect(viewModel.posts.map(\.id) == [20])
        #expect(viewModel.isLoading == false)
        #expect(viewModel.error == nil)
        #expect(postUseCase.requestedBestRanges == [.day, .week])
    }

    @MainActor
    @Test("Changing range discards a stale Algolia next page")
    func rangeChangeDiscardsStaleAlgoliaPage() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 30)], page: 0, totalPages: 3)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 31)], page: 1, totalPages: 3)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 40)], page: 0, totalPages: 1)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )
        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.month)
        searchUseCase.beforeResponse = { [weak viewModel] request in
            if request.dateRange == .pastMonth, request.page == 1 {
                await viewModel?.changeBestRange(.year)
            }
        }

        await viewModel.loadNextPage()

        #expect(viewModel.bestRange == .year)
        #expect(viewModel.posts.map(\.id) == [40])
        #expect(viewModel.isLoadingMore == false)
        #expect(viewModel.paginationError == nil)

        searchUseCase.beforeResponse = nil
        await viewModel.loadNextPage()
        let rangeRequests = searchUseCase.receivedRequests.filter { $0.query.isEmpty }
        #expect(rangeRequests.map(\.dateRange) == [.pastMonth, .pastMonth, .pastYear])
        #expect(rangeRequests.map(\.page) == [0, 1, 0])
    }

    @MainActor
    @Test("Best ranges preserve independent search state and pagination")
    func bestRangesPreserveSearchState() async throws {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 100)], page: 0, totalPages: 3)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 101)], page: 1, totalPages: 3)
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 30)], page: 0, totalPages: 2)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )
        viewModel.updateSearchQuery("swift")
        #expect(await waitForSearchCompletion(of: viewModel))
        await viewModel.loadNextSearchPage()
        #expect(await waitForSearchCompletion(of: viewModel))
        let searchResultIDs = viewModel.searchResults.map(\.id)
        let searchPage = viewModel.searchPage
        let canLoadMore = viewModel.canLoadMoreSearchResults
        #expect(searchResultIDs == [100, 101])
        #expect(searchPage == 1)
        #expect(canLoadMore)

        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.month)

        #expect(viewModel.posts.map(\.id) == [30])
        #expect(viewModel.searchQuery == "swift")
        #expect(viewModel.searchResults.map(\.id) == searchResultIDs)
        #expect(viewModel.searchPage == searchPage)
        #expect(viewModel.canLoadMoreSearchResults == canLoadMore)
        #expect(viewModel.isSearchInProgress == false)
        #expect(viewModel.searchAuthor == nil)
        #expect(viewModel.searchSort == .popular)
        #expect(viewModel.searchDateRange == .allTime)

        let monthRequest = try #require(searchUseCase.receivedRequests.last)
        #expect(monthRequest.query == "")
        #expect(monthRequest.author == nil)
        #expect(monthRequest.sort == .popular)
        #expect(monthRequest.dateRange == .pastMonth)
        #expect(monthRequest.page == 0)
        #expect(monthRequest.hitsPerPage == 20)
    }

    @MainActor
    @Test("Best Month paginates Algolia pages and stops at the final page")
    func monthPaginationStopsAtEnd() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        let searchUseCase = StubSearchUseCase()
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 1)], page: 0, totalPages: 2)
        searchUseCase.enqueuePage(
            posts: [SampleData.post(id: 1), SampleData.post(id: 2)],
            page: 1,
            totalPages: 2
        )
        searchUseCase.enqueuePage(posts: [SampleData.post(id: 3)], page: 0, totalPages: 1)
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: searchUseCase
        )
        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.month)
        await viewModel.loadNextPage()
        #expect(viewModel.posts.map(\.id) == [1, 2])
        let monthRequests = searchUseCase.receivedRequests.filter { $0.dateRange == .pastMonth }
        #expect(monthRequests.map(\.page) == [0, 1])
        #expect(monthRequests.map(\.query) == ["", ""])

        await viewModel.loadNextPage()
        #expect(searchUseCase.receivedRequests.filter { $0.dateRange == .pastMonth }.count == 2)

        await viewModel.changeBestRange(.year)
        #expect(viewModel.posts.map(\.id) == [3])
        let yearRequest = searchUseCase.receivedRequests.last
        #expect(yearRequest?.dateRange == .pastYear)
        #expect(yearRequest?.page == 0)
    }

    @MainActor
    @Test("Best range results receive bookmark and read annotations")
    func bestRangeResultsAnnotated() async {
        let postUseCase = StubPostUseCase()
        let first = SampleData.post(id: 1)
        let second = SampleData.post(id: 2)
        postUseCase.enqueue(.success([first, second]))
        postUseCase.enqueue(.success([first, second]))
        let bookmarksUseCase = StubBookmarksUseCase(posts: [first])
        let readStatusUseCase = StubReadStatusUseCase(readIDs: [2])
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: bookmarksUseCase),
            readStatusController: ReadStatusController(readStatusUseCase: readStatusUseCase),
            searchUseCase: StubSearchUseCase()
        )
        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.day)

        #expect(viewModel.posts.first(where: { $0.id == 1 })?.isBookmarked == true)
        #expect(viewModel.posts.first(where: { $0.id == 2 })?.isRead == true)

        let didBookmark = await viewModel.toggleBookmark(for: viewModel.posts[1])
        #expect(didBookmark)
        #expect(viewModel.posts.first(where: { $0.id == 2 })?.isBookmarked == true)

        viewModel.markPostRead(viewModel.posts[0])
        #expect(viewModel.posts.first(where: { $0.id == 1 })?.isRead == true)
    }

    @MainActor
    @Test("Leaving Best resets the range to the default list")
    func leavingBestResetsRange() async {
        let postUseCase = StubPostUseCase()
        postUseCase.enqueue(.success([SampleData.post(id: 1)]))
        postUseCase.enqueue(.success([SampleData.post(id: 2)]))
        postUseCase.enqueue(.success([SampleData.post(id: 3)]))
        postUseCase.enqueue(.success([SampleData.post(id: 4)]))
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: StubBookmarksUseCase()),
            searchUseCase: StubSearchUseCase()
        )

        await viewModel.changePostType(.best)
        await viewModel.changeBestRange(.day)
        #expect(viewModel.bestRange == .day)

        await viewModel.changePostType(.news)
        #expect(viewModel.bestRange == .default)
        #expect(viewModel.posts.map(\.id) == [3])

        await viewModel.changePostType(.best)
        #expect(viewModel.bestRange == .default)
        #expect(viewModel.posts.map(\.id) == [4])
        #expect(postUseCase.requestedTypes == [.best, .news, .best])
        #expect(postUseCase.requestedBestRanges == [.day])
    }

    @MainActor
    @Test("Vote details resolve on demand only for posts without vote links")
    func resolveVoteOnDemand() async throws {
        let postUseCase = StubPostUseCase()
        var resolved = SampleData.post(id: 7)
        resolved.voteLinks = VoteLinks(upvote: URL(string: "https://news.ycombinator.com/vote?id=7&how=up")!, unvote: nil)
        resolved.score = 123
        resolved.comments = [
            Comment(id: 1, age: "1h", text: "comment", by: "someone", level: 0, upvoted: false)
        ]
        postUseCase.postToReturn = resolved
        let bookmarksController = BookmarksController(bookmarksUseCase: StubBookmarksUseCase(posts: [SampleData.post(id: 7)]))
        let readStatusController = ReadStatusController(readStatusUseCase: StubReadStatusUseCase(readIDs: [7]))
        await bookmarksController.refreshBookmarks()
        await readStatusController.refreshReadStatus()
        let viewModel = FeedViewModel(
            postUseCase: postUseCase,
            voteUseCase: StubVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController,
            readStatusController: readStatusController,
            searchUseCase: StubSearchUseCase()
        )
        let searchResult = SampleData.post(id: 7)

        let result = try await viewModel.resolveVote(for: searchResult)

        #expect(postUseCase.requestedPostIDs == [7])
        #expect(result.id == 7)
        #expect(result.voteLinks?.upvote != nil)
        #expect(result.score == 123)
        #expect(result.comments == nil)
        #expect(result.isBookmarked == true)
        #expect(result.isRead == true)

        var alreadyResolved = SampleData.post(id: 8)
        alreadyResolved.voteLinks = resolved.voteLinks
        let unchanged = try await viewModel.resolveVote(for: alreadyResolved)
        #expect(unchanged == alreadyResolved)
        #expect(postUseCase.requestedPostIDs == [7])

        postUseCase.postToReturn = SampleData.post(id: 99)
        await #expect(throws: HackersKitError.self) {
            _ = try await viewModel.resolveVote(for: searchResult)
        }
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
    var beforeBestResponse: (@Sendable (BestRange, Int) async -> Void)?
    var postToReturn: Post?
    private(set) var requestedTypes: [PostType] = []
    private(set) var requestedPages: [Int] = []
    private(set) var requestedNextIDs: [Int?] = []
    private(set) var requestedBestRanges: [BestRange] = []
    private(set) var requestedBestPages: [Int] = []
    private(set) var requestedPostIDs: [Int] = []

    func enqueue(_ result: Result<[Post], Error>) {
        responses.append(result)
    }

    func getPosts(type: PostType, page: Int, nextId: Int?) async throws -> [Post] {
        requestedTypes.append(type)
        requestedPages.append(page)
        requestedNextIDs.append(nextId)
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

    func getBestPosts(range: BestRange, page: Int) async throws -> [Post] {
        requestedBestRanges.append(range)
        requestedBestPages.append(page)
        guard !responses.isEmpty else { return [] }
        let result = responses.removeFirst()
        await beforeBestResponse?(range, page)
        switch result {
        case let .success(posts):
            return posts
        case let .failure(error):
            throw error
        }
    }

    func getPost(id: Int) async throws -> Post {
        requestedPostIDs.append(id)
        guard let postToReturn else { throw StubError.network }
        return postToReturn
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
    var beforeResponse: (@Sendable (SearchRequest) async -> Void)?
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
        author: String?,
        sort: SearchSort,
        dateRange: SearchDateRange,
        page: Int,
        hitsPerPage: Int
    ) async throws -> SearchResultsPage {
        receivedQueries.append(query)
        let request = SearchRequest(
            query: query,
            author: author,
            sort: sort,
            dateRange: dateRange,
            page: page,
            hitsPerPage: hitsPerPage
        )
        receivedRequests.append(request)
        if shouldThrow { throw StubError.network }
        let queued = responses.isEmpty ? nil : responses.removeFirst()
        await beforeResponse?(request)
        if let queued {
            switch queued {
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

private struct SearchRequest: Sendable {
    let query: String
    let author: String?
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
    private var storedReadPostsDisplay: ReadPostsDisplay
    var swipeCollapseThreads: Bool = true
    var showNextCommentButton: Bool = true

    init(
        showThumbnails: Bool,
        rememberFeedCategory: Bool = false,
        lastFeedCategory: PostType? = nil,
        readPostsDisplay: ReadPostsDisplay = .dim
    ) {
        storedShowThumbnails = showThumbnails
        storedRememberFeedCategory = rememberFeedCategory
        storedLastFeedCategory = lastFeedCategory
        storedReadPostsDisplay = readPostsDisplay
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

    var readPostsDisplay: ReadPostsDisplay {
        get { storedReadPostsDisplay }
        set {
            storedReadPostsDisplay = newValue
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
