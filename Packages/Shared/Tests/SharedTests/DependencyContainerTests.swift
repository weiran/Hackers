//
//  DependencyContainerTests.swift
//  SharedTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

@testable import Data
@testable import Domain
import Foundation
@testable import Shared
import Testing

@Suite("DependencyContainer Overrides", .serialized)
struct DependencyContainerTests {
    init() {
        DependencyContainer.resetOverrides()
    }

    @MainActor
    @Test("Overrides inject custom implementations")
    func overridesInjectCustomDependencies() async {
        let stubRepository = StubPostRepository()
        let stubSettings = StubSettingsUseCase()
        let stubVoting = StubVotingStateProvider()
        let stubAuth = StubAuthenticationUseCase()
        let stubWhatsNew = StubWhatsNewUseCase()
        let stubBookmarks = StubBookmarksUseCase()
        let stubReadStatus = StubReadStatusUseCase()
        let stubHistory = StubHistoryUseCase()
        let stubSearch = StubSearchUseCase()
        let stubBookmarksController = BookmarksController(bookmarksUseCase: stubBookmarks)
        let stubReadStatusController = ReadStatusController(readStatusUseCase: stubReadStatus)
        let stubHistoryController = HistoryController(historyUseCase: stubHistory)
        let sessionService = SessionService(authenticationUseCase: stubAuth)
        let toastPresenter = ToastPresenter()

        DependencyContainer.setOverrides(
            DependencyContainer.Overrides(
                postUseCase: { stubRepository },
                voteUseCase: { stubRepository },
                commentUseCase: { stubRepository },
                settingsUseCase: { stubSettings },
                bookmarksUseCase: { stubBookmarks },
                readStatusUseCase: { stubReadStatus },
                historyUseCase: { stubHistory },
                searchUseCase: { stubSearch },
                votingStateProvider: { stubVoting },
                commentVotingStateProvider: { stubVoting },
                authenticationUseCase: { stubAuth },
                whatsNewUseCase: { stubWhatsNew },
                sessionService: { sessionService },
                toastPresenter: { toastPresenter },
                bookmarksController: { stubBookmarksController },
                readStatusController: { stubReadStatusController },
                historyController: { stubHistoryController }
            )
        )

        let container = DependencyContainer.shared

        #expect((container.getPostUseCase() as? StubPostRepository) === stubRepository)
        #expect((container.getVoteUseCase() as? StubPostRepository) === stubRepository)
        #expect((container.getCommentUseCase() as? StubPostRepository) === stubRepository)
        #expect((container.getSettingsUseCase() as? StubSettingsUseCase) === stubSettings)
        #expect((container.getBookmarksUseCase() as? StubBookmarksUseCase) === stubBookmarks)
        #expect((container.getReadStatusUseCase() as? StubReadStatusUseCase) === stubReadStatus)
        #expect((container.getHistoryUseCase() as? StubHistoryUseCase) === stubHistory)
        #expect((container.getSearchUseCase() as? StubSearchUseCase) === stubSearch)
        #expect((container.getVotingStateProvider() as? StubVotingStateProvider) === stubVoting)
        #expect(
            (container.getCommentVotingStateProvider() as? StubVotingStateProvider) === stubVoting
        )
        #expect((container.getAuthenticationUseCase() as? StubAuthenticationUseCase) === stubAuth)
        #expect((container.getWhatsNewUseCase() as? StubWhatsNewUseCase) === stubWhatsNew)
        #expect(await container.makeSessionService() === sessionService)
        #expect(await container.makeToastPresenter() === toastPresenter)
        #expect(await container.makeBookmarksController() === stubBookmarksController)
        #expect(await container.makeReadStatusController() === stubReadStatusController)
        #expect(await container.makeHistoryController() === stubHistoryController)

        DependencyContainer.resetOverrides()
    }

    @Test("Resetting overrides restores default singleton graph")
    func resetOverridesRestoresDefaults() {
        DependencyContainer.resetOverrides()
        let container = DependencyContainer.shared

        let postUseCase1 = container.getPostUseCase()
        let postUseCase2 = container.getPostUseCase()
        #expect((postUseCase1 as? PostRepository) === (postUseCase2 as? PostRepository))
        #expect((container.getSettingsUseCase() as? SettingsRepository) != nil)
        #expect((container.getReadStatusUseCase() as? ReadStatusRepository) != nil)
        #expect((container.getHistoryUseCase() as? HistoryRepository) != nil)
    }

    @Test("Default graph shares post repository across protocols")
    func defaultGraphSharesPostRepository() {
        DependencyContainer.resetOverrides()
        let container = DependencyContainer.shared

        let post = container.getPostUseCase()
        let vote = container.getVoteUseCase()
        let comment = container.getCommentUseCase()

        #expect((post as? PostRepository) === (vote as? PostRepository))
        #expect((vote as? PostRepository) === (comment as? PostRepository))
    }

    @MainActor
    @Test("Overrides can be partially specified without affecting defaults")
    func partialOverridesFallbackToDefaults() async {
        DependencyContainer.resetOverrides()
        let stubSettings = StubSettingsUseCase()
        DependencyContainer.setOverrides(
            DependencyContainer.Overrides(
                settingsUseCase: { stubSettings }
            )
        )

        let container = DependencyContainer.shared
        #expect((container.getSettingsUseCase() as? StubSettingsUseCase) === stubSettings)
        #expect((container.getPostUseCase() as? PostRepository) != nil)

        DependencyContainer.resetOverrides()
    }
}

// MARK: - Stubs

private final class StubPostRepository: PostUseCase, VoteUseCase, CommentUseCase, @unchecked Sendable {
    func getPosts(type _: PostType, page _: Int, nextId _: Int?) async throws -> [Post] { [] }
    func getPost(id _: Int) async throws -> Post { throw HackersKitError.scraperError }
    func getComments(for _: Post) async throws -> [Domain.Comment] { [] }
    func submitComment(
        _ request: CommentSubmissionRequest,
        baselineChildIDs _: Set<Int>
    ) async throws -> CommentSubmissionOutcome {
        .unconfirmed(CommentSubmissionAttempt(
            request: request,
            baselineChildIDs: [],
            startedAt: Date()
        ))
    }
    func reconcileComment(_: CommentSubmissionAttempt) async throws -> SubmittedComment? { nil }
    func upvote(post _: Post) async throws {}
    func upvote(comment _: Domain.Comment, for _: Post) async throws {}
    func unvote(post _: Post) async throws {}
    func unvote(comment _: Domain.Comment, for _: Post) async throws {}
}

private final class StubSettingsUseCase: SettingsUseCase, @unchecked Sendable {
    var safariReaderMode: Bool = false
    var linkBrowserMode: LinkBrowserMode = .inAppBrowser
    var showThumbnails: Bool = true
    var rememberFeedCategory: Bool = false
    var lastFeedCategory: PostType?
    var textSize: TextSize = .medium
    var tapToOpen: TapToOpen = .comments
    var compactFeedDesign: Bool = false
    var readPostsDisplay: ReadPostsDisplay = .dim
    var swipeCollapseThreads: Bool = true
    var showNextCommentButton: Bool = true
    func clearCache() async {}
    func cacheUsageBytes() async -> Int64 { 0 }
}

private final class StubVotingStateProvider:
    VotingStateProvider, CommentVotingStateProvider, @unchecked Sendable
{
    func votingState(for item: any Votable) -> VotingState {
        VotingState(isUpvoted: item.upvoted, score: nil, canVote: true, isVoting: false)
    }

    func upvote(item _: any Votable) async throws {}
    func upvoteComment(_ comment: Domain.Comment, for _: Post) async throws {}
    func unvote(item _: any Votable) async throws {}
    func unvoteComment(_ comment: Domain.Comment, for _: Post) async throws {}
}

private final class StubAuthenticationUseCase: AuthenticationUseCase, @unchecked Sendable {
    func authenticate(username _: String, password _: String) async throws {}
    func logout() async throws {}
    func isAuthenticated() async -> Bool { false }
    func getCurrentUser() async -> User? { nil }
}

private final class StubWhatsNewUseCase: WhatsNewUseCase, @unchecked Sendable {
    private var shouldShow = true

    func shouldShowWhatsNew(currentVersion _: String, forceShow: Bool) -> Bool {
        forceShow || shouldShow
    }

    func markWhatsNewShown(for _: String) {
        shouldShow = false
    }
}

private final class StubBookmarksUseCase: BookmarksUseCase, @unchecked Sendable {
    var toggledPosts: [Post] = []
    var storedPosts: [Post] = []

    func bookmarkedIDs() async -> Set<Int> {
        Set(storedPosts.map(\.id))
    }

    func bookmarkedPosts() async -> [Post] {
        storedPosts
    }

    @discardableResult
    func toggleBookmark(post: Post) async throws -> Bool {
        toggledPosts.append(post)
        if let index = storedPosts.firstIndex(where: { $0.id == post.id }) {
            storedPosts.remove(at: index)
            return false
        } else {
            storedPosts.append(post)
            return true
        }
    }
}

private final class StubHistoryUseCase: HistoryUseCase, @unchecked Sendable {
    var items: [HistoryItem] = []

    func historyItems() async -> [HistoryItem] { items }

    func recordVisit(post: Post) async {
        items.removeAll { $0.post.id == post.id }
        items.insert(HistoryItem(post: post, openedAt: Date()), at: 0)
    }

    func removeHistory(id: Int) async {
        items.removeAll { $0.post.id == id }
    }

    func clearHistory() async {
        items.removeAll()
    }
}

private final class StubReadStatusUseCase: ReadStatusUseCase, @unchecked Sendable {
    var readIDs: Set<Int> = []

    func readPostIDs() async -> Set<Int> {
        readIDs
    }

    func markPostRead(id: Int) async {
        readIDs.insert(id)
    }
}

private final class StubSearchUseCase: SearchUseCase, @unchecked Sendable {
    func searchPosts(
        query _: String,
        author _: String?,
        sort _: SearchSort,
        dateRange _: SearchDateRange,
        page: Int,
        hitsPerPage _: Int
    ) async throws -> SearchResultsPage {
        SearchResultsPage(posts: [], page: page, totalPages: 0, totalResults: 0, hasMore: false)
    }
}
