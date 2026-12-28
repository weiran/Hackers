//
//  FeedViewModel.swift
//  Feed
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Combine
import Domain
import Foundation
import Observation
import Shared
import SwiftUI

@MainActor
@Observable
public final class FeedViewModel: @unchecked Sendable {
    public var isLoadingMore = false
    public private(set) var paginationError: Error?
    public private(set) var postType: Domain.PostType = .news
    public private(set) var bestRange: BestRange = .default

    private var paginator = FeedPaginator()
    private var feedGeneration = 0
    private var fetchedFeedPosts: [Domain.Post] = []
    private var hiddenByReadPostIDs: Set<Int> = []
    private var hiddenReadPosts: [Domain.Post] = []
    private var hasOnlyHiddenReadPosts = false
    private var hasOnlyFilteredPosts = false
    private var isShowingReadPostsOverride = false

    private let postUseCase: any PostUseCase
    private let voteUseCase: any VoteUseCase
    private let bookmarksController: BookmarksController
    private let readStatusController: ReadStatusController
    private let storyFiltersController: StoryFiltersController
    private let searchUseCase: any SearchUseCase
    private let historyController: HistoryController
    private let feedLoader: LoadingStateManager<[Domain.Post]>
    private var settingsUseCase: any SettingsUseCase
    private var settingsCancellable: AnyCancellable?
    private var bookmarksObservation: AnyCancellable?
    private var readStatusObservation: AnyCancellable?
    private var storyFiltersObservation: AnyCancellable?
    private var settingsReloadTask: Task<Void, Never>?
    private var filterBackfillTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var rememberFeedCategorySetting: Bool
    private var searchResultIds: Set<Int> = Set()
    private let searchHitsPerPage = 20

    private var pageFetcher: FeedPageFetcher {
        FeedPageFetcher(
            postUseCase: postUseCase,
            searchUseCase: searchUseCase,
            searchHitsPerPage: searchHitsPerPage
        )
    }

    public var posts: [Domain.Post] { feedLoader.data }
    public var isLoading: Bool { feedLoader.isLoading }
    public var error: Error? { feedLoader.error }
    public var isAllCaughtUp: Bool { hasOnlyHiddenReadPosts && posts.isEmpty && error == nil }
    public var isAllFilteredOut: Bool {
        hasOnlyFilteredPosts && !hasOnlyHiddenReadPosts && posts.isEmpty && error == nil
    }
    public var showThumbnails: Bool
    private var tapToOpen: TapToOpen
    public var compactFeedDesign: Bool
    public var readPostsDisplay: ReadPostsDisplay
    public var dimsReadPosts: Bool { readPostsDisplay.dimsReadPosts }
    public private(set) var searchAuthor: String?
    public var searchQuery: String = ""
    public var searchResults: [Domain.Post] = []
    public var isSearchInProgress = false
    public var isLoadingMoreSearchResults = false
    public var searchError: Error?
    public var searchSort: SearchSort = .popular
    public var searchDateRange: SearchDateRange = .allTime
    public var searchPage = 0
    public var canLoadMoreSearchResults = false
    public var hasActiveSearch: Bool {
        searchAuthor != nil || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var shouldHideReadPosts: Bool {
        postType != .bookmarks && readPostsDisplay.hidesReadPosts && !isShowingReadPostsOverride
    }

    private var hasLoadedOrIsLoadingFeed: Bool {
        feedLoader.hasAttemptedLoad || isLoading || !posts.isEmpty || hasOnlyHiddenReadPosts || hasOnlyFilteredPosts
    }

    @MainActor
    public init(
        postUseCase: any PostUseCase = DependencyContainer.shared.getPostUseCase(),
        voteUseCase: any VoteUseCase = DependencyContainer.shared.getVoteUseCase(),
        settingsUseCase: any SettingsUseCase = DependencyContainer.shared.getSettingsUseCase(),
        bookmarksController: BookmarksController? = nil,
        readStatusController: ReadStatusController? = nil,
        storyFiltersController: StoryFiltersController? = nil,
        searchUseCase: any SearchUseCase = DependencyContainer.shared.getSearchUseCase(),
        historyController: HistoryController? = nil,
        library: Bool = false
    ) {
        self.postUseCase = postUseCase
        self.voteUseCase = voteUseCase
        self.settingsUseCase = settingsUseCase
        self.bookmarksController = bookmarksController ?? DependencyContainer.shared.makeBookmarksController()
        self.readStatusController = readStatusController ?? DependencyContainer.shared.makeReadStatusController()
        self.storyFiltersController = storyFiltersController ?? DependencyContainer.shared.makeStoryFiltersController()
        self.searchUseCase = searchUseCase
        self.historyController = historyController ?? DependencyContainer.shared.makeHistoryController()
        showThumbnails = settingsUseCase.showThumbnails
        tapToOpen = settingsUseCase.tapToOpen
        compactFeedDesign = settingsUseCase.compactFeedDesign
        readPostsDisplay = settingsUseCase.readPostsDisplay
        let rememberSetting = settingsUseCase.rememberFeedCategory
        rememberFeedCategorySetting = rememberSetting
        let initialPostType: Domain.PostType
        if library {
            initialPostType = .bookmarks
        } else if rememberSetting, let storedPostType = settingsUseCase.lastFeedCategory, storedPostType != .bookmarks {
            initialPostType = storedPostType
        } else {
            initialPostType = .news
        }
        postType = initialPostType
        paginator = FeedPaginator(usesCursorPagination: initialPostType.usesCursorPagination)
        feedLoader = LoadingStateManager(initialData: [])
        configureFeedLoader()
        settingsCancellable = startObservingSettings()
        bookmarksObservation = startObservingBookmarks()
        readStatusObservation = startObservingReadStatus()
        storyFiltersObservation = startObservingStoryFilters()
    }
}

extension FeedViewModel {
    @MainActor
    public func loadFeed() async {
        await feedLoader.loadIfNeeded()
    }

    @MainActor
    public func loadNextPage() async {
        guard !isLoadingMore, !isLoading, !posts.isEmpty, postType != .bookmarks, !paginator.hasReachedEnd else {
            return
        }

        let generation = feedGeneration
        let activePostType = postType
        var localPaginator = paginator

        isLoadingMore = true
        paginationError = nil
        defer {
            if generation == feedGeneration { isLoadingMore = false }
        }

        do {
            _ = await storyFiltersController.refreshFilters()
            guard generation == feedGeneration else { return }
            let hideRead = shouldHideReadPosts
            let predicate = currentStoryPredicate()
            guard let batch = try await loadPages(
                using: &localPaginator,
                postType: activePostType,
                generation: generation,
                commitEachPage: true,
                shouldInclude: { post in predicate(post) && (!hideRead || !post.isRead) }
            ) else {
                return
            }

            guard generation == feedGeneration else { return }
            paginator = localPaginator
            fetchedFeedPosts.append(contentsOf: batch.allPosts)
            if hideRead {
                hiddenByReadPostIDs.formUnion(batch.allPosts.filter(\.isRead).map(\.id))
            }
            if !batch.visiblePosts.isEmpty {
                feedLoader.data.append(contentsOf: batch.visiblePosts)
            }
        } catch {
            if generation == feedGeneration { paginationError = error }
        }
    }

    private func loadPages(
        using localPaginator: inout FeedPaginator,
        postType activePostType: Domain.PostType,
        generation: Int,
        commitEachPage: Bool,
        shouldInclude: (Domain.Post) -> Bool
    ) async throws -> FeedBatchResult? {
        let fetcher = pageFetcher
        let range = bestRange
        return try await localPaginator.loadBatch(
            fetchPage: { request in
                try await fetcher.fetchPage(
                    postType: activePostType, bestRange: range, page: request.page, nextId: request.cursorID
                )
            },
            annotate: { [weak self] rawPosts in
                guard let self else { return rawPosts }
                await self.bookmarksController.refreshBookmarks()
                await self.readStatusController.refreshReadStatus()
                return self.annotatedPosts(from: rawPosts)
            },
            shouldContinue: { [weak self] in
                self?.feedGeneration == generation
            },
            onPageConsumed: { [weak self] updatedPaginator in
                guard commitEachPage, let self, self.feedGeneration == generation else { return }
                self.paginator = updatedPaginator
            },
            shouldInclude: shouldInclude
        )
    }

    @MainActor
    public func showReadPosts() {
        guard !hiddenReadPosts.isEmpty else { return }
        isShowingReadPostsOverride = true
        hiddenByReadPostIDs.removeAll(keepingCapacity: true)
        hasOnlyHiddenReadPosts = false
        hasOnlyFilteredPosts = false
        let predicate = currentStoryPredicate()
        let visible = fetchedFeedPosts.filter { predicate($0) }
        feedLoader.data = annotatedPosts(from: visible)
        hiddenReadPosts = []
    }

    @MainActor
    @discardableResult
    public func hideDomain(_ domain: String) async -> Bool {
        do {
            let previous = storyFiltersController.filters
            let updated = try await storyFiltersController.addDomain(domain)
            guard updated != previous else { return false }
            applyCurrentStoryFilters()
            return true
        } catch {
            return false
        }
    }

    @MainActor
    @discardableResult
    public func unhideDomain(_ domain: String) async -> Bool {
        do {
            let previous = storyFiltersController.filters
            let updated = try await storyFiltersController.removeDomain(domain)
            guard updated != previous else { return false }
            applyCurrentStoryFilters()
            return true
        } catch {
            return false
        }
    }

    public func clearPaginationError() {
        paginationError = nil
    }

    @MainActor
    public func vote(on post: Domain.Post, upvote: Bool) async throws {
        if upvote {
            try await voteUseCase.upvote(post: post)
        }
        // Unvote removed; do nothing when upvote == false
    }

    @MainActor
    public func refreshFeed() async {
        reset()
        await feedLoader.refresh()
    }

    private func fetchFeed() async throws -> [Domain.Post] {
        let generation = feedGeneration
        let activePostType = postType
        if activePostType == .bookmarks {
            let storedPosts = await bookmarksController.bookmarkedPosts()
            await readStatusController.refreshReadStatus()
            guard generation == feedGeneration else { return [] }
            let annotated = readStatusController.annotatedPosts(from: storedPosts)
            var seen: Set<Int> = []
            let unique = annotated.filter { seen.insert($0.id).inserted }
            paginator.reset(usesCursorPagination: false)
            fetchedFeedPosts = []
            hiddenByReadPostIDs = []
            hiddenReadPosts = []
            hasOnlyHiddenReadPosts = false
            hasOnlyFilteredPosts = false
            return unique
        }

        _ = await storyFiltersController.refreshFilters()
        guard generation == feedGeneration else { return [] }

        let hideRead = shouldHideReadPosts
        let storyPredicate = currentStoryPredicate()
        var localPaginator = FeedPaginator(usesCursorPagination: activePostType.usesCursorPagination)

        guard let batch = try await loadPages(
            using: &localPaginator,
            postType: activePostType,
            generation: generation,
            commitEachPage: false,
            shouldInclude: { post in storyPredicate(post) && (!hideRead || !post.isRead) }
        ) else {
            return []
        }

        // LoadingStateManager protects its data, but the paginator and empty-state
        // metadata belong to this model and must follow the same feed refresh.
        guard generation == feedGeneration else { return [] }
        paginator = localPaginator
        fetchedFeedPosts = batch.allPosts
        hiddenByReadPostIDs = hideRead ? Set(batch.allPosts.filter(\.isRead).map(\.id)) : []
        if batch.visiblePosts.isEmpty {
            let revealableReadPosts = hideRead
                ? batch.hiddenPosts.filter { $0.isRead && storyPredicate($0) }
                : []
            hiddenReadPosts = revealableReadPosts
            hasOnlyHiddenReadPosts = !revealableReadPosts.isEmpty
            hasOnlyFilteredPosts = revealableReadPosts.isEmpty
                && batch.allPosts.contains { !storyPredicate($0) }
        } else {
            hiddenReadPosts = []
            hasOnlyHiddenReadPosts = false
            hasOnlyFilteredPosts = false
        }
        return batch.visiblePosts
    }

    @MainActor
    public func changePostType(_ newType: Domain.PostType) async {
        guard postType != .bookmarks, newType != .bookmarks, postType != newType else { return }

        settingsReloadTask?.cancel()
        settingsReloadTask = nil
        bestRange = .default
        postType = newType
        persistLastFeedCategoryIfNeeded()
        reset(clearPosts: true)  // Clear posts immediately to prevent flash of old data
        await feedLoader.refresh()
    }

    @MainActor
    public func changeBestRange(_ range: BestRange) async {
        guard postType == .best, bestRange != range else { return }

        settingsReloadTask?.cancel()
        settingsReloadTask = nil
        bestRange = range
        reset(clearPosts: true)
        await feedLoader.refresh()
    }

    @MainActor
    private func reset(clearPosts: Bool = false) {
        if clearPosts {
            feedLoader.data = []
            fetchedFeedPosts = []
            hiddenByReadPostIDs = []
            hiddenReadPosts = []
            hasOnlyHiddenReadPosts = false
            hasOnlyFilteredPosts = false
        }
        filterBackfillTask?.cancel()
        filterBackfillTask = nil
        isShowingReadPostsOverride = false
        paginator.reset(usesCursorPagination: postType.usesCursorPagination)
        feedGeneration += 1
        isLoadingMore = false
        paginationError = nil
        feedLoader.reset()
    }

    private func persistLastFeedCategoryIfNeeded() {
        guard rememberFeedCategorySetting else { return }
        settingsUseCase.lastFeedCategory = postType
    }

    // MARK: - Post Updates

    @MainActor
    public func profilePost(_ item: Domain.Post) -> Domain.Post {
        var post = item
        if let cached = posts.first(where: { $0.id == item.id && $0.by == item.by }),
           cached.voteLinks != nil || cached.upvoted {
            post.voteLinks = cached.voteLinks
            post.upvoted = cached.upvoted
            post.score = cached.score
        }
        post.isBookmarked = bookmarksController.isBookmarked(post.id)
        post.isRead = readStatusController.isRead(post.id)
        return post
    }

    // Algolia has no session-specific vote links. Resolve them only on an explicit tap.
    public func resolveProfileVote(for post: Domain.Post) async throws -> Domain.Post {
        guard post.voteLinks == nil else { return post }
        return try await resolveVoteLinks(for: post)
    }

    public func resolveVote(for post: Domain.Post) async throws -> Domain.Post {
        guard post.voteLinks == nil else { return post }
        var resolved = try await resolveVoteLinks(for: post)
        if let current = posts.first(where: { $0.id == post.id }) {
            resolved.isRead = current.isRead
            resolved.isBookmarked = current.isBookmarked
        }
        return resolved
    }

    private func resolveVoteLinks(for post: Domain.Post) async throws -> Domain.Post {
        var resolved = try await postUseCase.getPost(id: post.id)
        guard resolved.id == post.id else { throw HackersKitError.requestFailure }
        resolved.comments = nil
        resolved.isBookmarked = bookmarksController.isBookmarked(post.id)
        resolved.isRead = readStatusController.isRead(post.id)
        return resolved
    }

    public func replacePost(_ updatedPost: Domain.Post) {
        var postToStore = updatedPost
        let currentReadState = feedLoader.data.first(where: { $0.id == updatedPost.id })?.isRead
            ?? searchResults.first(where: { $0.id == updatedPost.id })?.isRead
            ?? readStatusController.isRead(updatedPost.id)
        postToStore.isRead = currentReadState

        if let index = feedLoader.data.firstIndex(where: { $0.id == updatedPost.id }) {
            feedLoader.data[index] = postToStore
        }
        if let fetchedIndex = fetchedFeedPosts.firstIndex(where: { $0.id == updatedPost.id }) {
            fetchedFeedPosts[fetchedIndex] = postToStore
        }
        if let searchIndex = searchResults.firstIndex(where: { $0.id == updatedPost.id }) {
            searchResults[searchIndex] = postToStore
        }
    }

    @MainActor
    public func toggleBookmark(for post: Domain.Post) async -> Bool {
        let newState = await bookmarksController.toggle(post: post)
        await handleBookmarksUpdate(postId: post.id, isBookmarked: newState)
        return newState
    }

    @MainActor
    private func updateBookmarkState(for postId: Int, isBookmarked: Bool) {
        if let index = feedLoader.data.firstIndex(where: { $0.id == postId }) {
            feedLoader.data[index].isBookmarked = isBookmarked
        }
        if let index = fetchedFeedPosts.firstIndex(where: { $0.id == postId }) {
            fetchedFeedPosts[index].isBookmarked = isBookmarked
        }
        if let index = searchResults.firstIndex(where: { $0.id == postId }) {
            searchResults[index].isBookmarked = isBookmarked
        }
    }

    public func opensArticle(for post: Post) -> Bool {
        tapToOpen == .article && !HackerNewsConstants.isItemURL(post.url)
    }

    /// Feed rows and widget links use the same browser preference and split-view behaviour.
    public func openPost(
        _ post: Post,
        presentation: PostLinkPresentation,
        in navigation: any NavigationStoreProtocol,
        isSidebar: Bool
    ) {
        markPostRead(post)
        guard !HackerNewsConstants.isItemURL(post.url) else {
            navigation.showPost(post)
            return
        }
        if settingsUseCase.linkBrowserMode == .customBrowser,
           presentation == .collapsedBrowser || !isSidebar {
            navigation.showPostLink(post, presentation: presentation)
            return
        }
        if isSidebar || presentation == .expandedComments {
            navigation.showPost(post)
        }
        if presentation == .collapsedBrowser,
           !navigation.openURLInPrimaryContext(post.url, pushOntoDetailStack: false) {
            LinkOpener.openURL(post.url, with: post)
        }
    }

    @MainActor
    public func markPostRead(_ post: Domain.Post) {
        updateReadState(for: post.id, isRead: true)
        Task { [readStatusController] in
            await readStatusController.markRead(postID: post.id)
        }
        Task { [historyController] in
            await historyController.recordVisit(post: post)
        }
    }

    @MainActor
    private func updateReadState(for postId: Int, isRead: Bool) {
        if let index = feedLoader.data.firstIndex(where: { $0.id == postId }) {
            feedLoader.data[index].isRead = isRead
        }
        if let index = fetchedFeedPosts.firstIndex(where: { $0.id == postId }) {
            fetchedFeedPosts[index].isRead = isRead
        }
        if let index = searchResults.firstIndex(where: { $0.id == postId }) {
            searchResults[index].isRead = isRead
        }
    }

    @MainActor
    private func handleBookmarksUpdate(postId: Int, isBookmarked: Bool) async {
        updateBookmarkState(for: postId, isBookmarked: isBookmarked)

        if postType == .bookmarks {
            let posts = await bookmarksController.bookmarkedPosts()
            await readStatusController.refreshReadStatus()
            guard postType == .bookmarks else { return }
            let annotatedPosts = readStatusController.annotatedPosts(from: posts)
            withAnimation(.easeInOut) {
                feedLoader.data = annotatedPosts
            }
        }
    }

    func updateSearchAuthor(_ author: String?) {
        guard author != searchAuthor else { return }
        searchAuthor = author
        updateSearchQuery(searchQuery)
    }

    @MainActor
    public func updateSearchQuery(_ query: String) {
        searchTask?.cancel()
        searchQuery = query
        searchError = nil
        isLoadingMoreSearchResults = false

        searchPage = 0
        canLoadMoreSearchResults = false
        searchResultIds = []
        searchResults = []
        isSearchInProgress = hasActiveSearch
        guard hasActiveSearch else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        loadSearchPage(query: trimmed, page: 0)
    }

    @MainActor
    public func updateSearchSort(_ sort: SearchSort) {
        guard searchSort != sort else { return }
        searchSort = sort
        guard hasActiveSearch else { return }
        updateSearchQuery(searchQuery)
    }

    @MainActor
    public func updateSearchDateRange(_ dateRange: SearchDateRange) {
        guard searchDateRange != dateRange else { return }
        searchDateRange = dateRange
        guard hasActiveSearch else { return }
        updateSearchQuery(searchQuery)
    }

    @MainActor
    public func loadNextSearchPage() async {
        guard hasActiveSearch,
              canLoadMoreSearchResults,
              !isSearchInProgress,
              !isLoadingMoreSearchResults
        else { return }

        isLoadingMoreSearchResults = true
        searchError = nil
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        loadSearchPage(query: trimmed, page: searchPage + 1)
    }

    private func loadSearchPage(query: String, page: Int) {
        let author = searchAuthor
        let currentSort = searchSort
        let currentDateRange = searchDateRange
        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let resultsPage = try await self.searchUseCase.searchPosts(
                    query: query,
                    author: author,
                    sort: currentSort,
                    dateRange: currentDateRange,
                    page: page,
                    hitsPerPage: self.searchHitsPerPage
                )
                if Task.isCancelled { return }
                await self.bookmarksController.refreshBookmarks()
                await self.readStatusController.refreshReadStatus()
                guard !Task.isCancelled else { return }
                let annotated = self.annotatedPosts(from: resultsPage.posts)
                let uniquePosts = annotated.filter { self.searchResultIds.insert($0.id).inserted }
                self.searchResults.append(contentsOf: uniquePosts)
                self.searchPage = resultsPage.page
                self.canLoadMoreSearchResults = resultsPage.hasMore
                self.isSearchInProgress = false
                self.isLoadingMoreSearchResults = false
                self.searchError = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.isSearchInProgress = false
                self.isLoadingMoreSearchResults = false
                self.canLoadMoreSearchResults = false
                self.searchError = error
            }
        }
    }
}

extension FeedViewModel {
    func refreshBookmarkAnnotations() async {
        await bookmarksController.refreshBookmarks()
        if postType == .bookmarks {
            let posts = await bookmarksController.bookmarkedPosts()
            await readStatusController.refreshReadStatus()
            guard postType == .bookmarks else { return }
            feedLoader.data = readStatusController.annotatedPosts(from: posts)
        } else {
            feedLoader.data = bookmarksController.annotatedPosts(from: feedLoader.data)
        }
        searchResults = bookmarksController.annotatedPosts(from: searchResults)
    }

}

private extension FeedViewModel {
    func configureFeedLoader() {
        // Set up the loading function after initialization.
        feedLoader.setLoadFunction(
            shouldSkipLoad: { [weak self] posts in
                if !posts.isEmpty { return true }
                return MainActor.assumeIsolated {
                    self?.isAllCaughtUp == true || self?.isAllFilteredOut == true
                }
            },
            loadData: { [weak self] in
                try await self?.fetchFeed() ?? []
            }
        )
    }

    func currentStoryPredicate() -> (Domain.Post) -> Bool {
        let activeFilters = storyFiltersController.filters
        return { post in
            !activeFilters.matches(post)
        }
    }

    func applyCurrentStoryFilters() {
        guard postType != .bookmarks, hasLoadedOrIsLoadingFeed, !fetchedFeedPosts.isEmpty else { return }
        let predicate = currentStoryPredicate()
        let visible = fetchedFeedPosts.filter { post in
            predicate(post) && !hiddenByReadPostIDs.contains(post.id)
        }
        if visible.isEmpty {
            let revealableReadPosts = fetchedFeedPosts.filter { post in
                hiddenByReadPostIDs.contains(post.id) && predicate(post)
            }
            hiddenReadPosts = revealableReadPosts
            hasOnlyHiddenReadPosts = !revealableReadPosts.isEmpty
            hasOnlyFilteredPosts = revealableReadPosts.isEmpty
                && fetchedFeedPosts.contains { !predicate($0) }
            feedLoader.data = []

            if !paginator.hasReachedEnd, !isLoading, !isLoadingMore {
                filterBackfillTask?.cancel()
                filterBackfillTask = Task { @MainActor [weak self] in
                    await self?.loadMoreAfterFilterEmptiedFeed()
                }
            }
        } else {
            filterBackfillTask?.cancel()
            filterBackfillTask = nil
            hiddenReadPosts = []
            hasOnlyHiddenReadPosts = false
            hasOnlyFilteredPosts = false
            feedLoader.data = annotatedPosts(from: visible)
        }
    }

    func loadMoreAfterFilterEmptiedFeed() async {
        guard !isLoadingMore, !isLoading, postType != .bookmarks, !paginator.hasReachedEnd else { return }

        let generation = feedGeneration
        let activePostType = postType
        var localPaginator = paginator

        isLoadingMore = true
        defer {
            if generation == feedGeneration { isLoadingMore = false }
        }

        do {
            let hideRead = shouldHideReadPosts
            let predicate = currentStoryPredicate()
            guard let batch = try await loadPages(
                using: &localPaginator,
                postType: activePostType,
                generation: generation,
                commitEachPage: true,
                shouldInclude: { post in predicate(post) && (!hideRead || !post.isRead) }
            ) else {
                return
            }

            guard generation == feedGeneration else { return }
            paginator = localPaginator
            fetchedFeedPosts.append(contentsOf: batch.allPosts)
            if hideRead {
                hiddenByReadPostIDs.formUnion(batch.allPosts.filter(\.isRead).map(\.id))
            }
            if !batch.visiblePosts.isEmpty {
                hiddenReadPosts = []
                hasOnlyHiddenReadPosts = false
                hasOnlyFilteredPosts = false
                feedLoader.data = annotatedPosts(from: batch.visiblePosts)
            } else {
                let revealableReadPosts = fetchedFeedPosts.filter { post in
                    hiddenByReadPostIDs.contains(post.id) && predicate(post)
                }
                hiddenReadPosts = revealableReadPosts
                hasOnlyHiddenReadPosts = !revealableReadPosts.isEmpty
                hasOnlyFilteredPosts = revealableReadPosts.isEmpty
                    && fetchedFeedPosts.contains { !predicate($0) }
            }
        } catch {
            if generation == feedGeneration { paginationError = error }
        }
    }

    func startObservingStoryFilters() -> AnyCancellable {
        storyFiltersController.notificationCenter.publisher(for: .storyFiltersDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyCurrentStoryFilters()
            }
    }

    func scheduleReadPostsReload() {
        settingsReloadTask?.cancel()
        settingsReloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.refreshFeed()
        }
    }

    func startObservingSettings() -> AnyCancellable {
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let currentValue = self.settingsUseCase.showThumbnails
                if self.showThumbnails != currentValue {
                    self.showThumbnails = currentValue
                }
                self.tapToOpen = self.settingsUseCase.tapToOpen
                let compactValue = self.settingsUseCase.compactFeedDesign
                if self.compactFeedDesign != compactValue {
                    self.compactFeedDesign = compactValue
                }
                let readPostsValue = self.settingsUseCase.readPostsDisplay
                if self.readPostsDisplay != readPostsValue {
                    let hidingChanged = self.readPostsDisplay.hidesReadPosts != readPostsValue.hidesReadPosts
                    self.readPostsDisplay = readPostsValue
                    if hidingChanged, self.postType != .bookmarks, self.hasLoadedOrIsLoadingFeed {
                        self.scheduleReadPostsReload()
                    }
                }
                let rememberValue = self.settingsUseCase.rememberFeedCategory
                if self.postType != .bookmarks, self.rememberFeedCategorySetting != rememberValue {
                    self.rememberFeedCategorySetting = rememberValue
                    if rememberValue {
                        self.settingsUseCase.lastFeedCategory = self.postType
                    } else {
                        self.settingsUseCase.lastFeedCategory = nil
                    }
                }
            }
    }

    func startObservingBookmarks() -> AnyCancellable {
        NotificationCenter.default.publisher(for: .bookmarksDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let postId = notification.userInfo?["postId"] as? Int,
                       let isBookmarked = notification.userInfo?["isBookmarked"] as? Bool {
                        await self.handleBookmarksUpdate(postId: postId, isBookmarked: isBookmarked)
                    } else {
                        await self.refreshBookmarkAnnotations()
                    }
                }
            }
    }

    func startObservingReadStatus() -> AnyCancellable {
        NotificationCenter.default.publisher(for: .readStatusDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let postId = notification.userInfo?["postId"] as? Int,
                       let isRead = notification.userInfo?["isRead"] as? Bool {
                        self.updateReadState(for: postId, isRead: isRead)
                        return
                    }

                    _ = await self.readStatusController.refreshReadStatus()
                    self.feedLoader.data = self.readStatusController.annotatedPosts(from: self.feedLoader.data)
                    self.searchResults = self.readStatusController.annotatedPosts(from: self.searchResults)
                }
            }
    }

    @MainActor
    func annotatedPosts(from posts: [Domain.Post]) -> [Domain.Post] {
        readStatusController.annotatedPosts(from: bookmarksController.annotatedPosts(from: posts))
    }
}
