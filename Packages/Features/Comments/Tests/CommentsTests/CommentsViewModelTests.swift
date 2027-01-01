//
//  CommentsViewModelTests.swift
//  CommentsTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

@testable import Comments
import Domain
import Foundation
import Shared
import Testing

@Suite("CommentsViewModel Tests")
struct CommentsViewModelTests {
    let mockPostUseCase: MockPostUseCase
    let mockCommentUseCase: MockCommentUseCase
    let mockVoteUseCase: MockVoteUseCase
    let mockBookmarksUseCase: MockBookmarksUseCase
    let bookmarksController: BookmarksController
    let testPost: Post
    let sut: CommentsViewModel

    @MainActor
    init() {
        mockPostUseCase = MockPostUseCase()
        mockCommentUseCase = MockCommentUseCase()
        mockVoteUseCase = MockVoteUseCase()
        mockBookmarksUseCase = MockBookmarksUseCase()
        bookmarksController = BookmarksController(bookmarksUseCase: mockBookmarksUseCase)

        testPost = Post(
            id: 1,
            url: URL(string: "https://example.com")!,
            title: "Test Post",
            age: "1 hour ago",
            commentsCount: 5,
            by: "testuser",
            score: 100,
            postType: .news,
            upvoted: false,
        )

        sut = CommentsViewModel(
            post: testPost,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController
        )
    }

    // MARK: - Loading Comments Tests

    @Test("Loading comments handles failure gracefully")
    @MainActor
    func loadCommentsFailure() async {
        // Given
        mockPostUseCase.shouldThrowError = true

        // When
        await sut.loadComments()

        // Then
        #expect(sut.comments.isEmpty)
        #expect(sut.visibleComments.isEmpty)
        #expect(!sut.isLoading)
        #expect(!sut.isPostLoading)
        #expect(sut.error != nil)
    }

    @Test("Loading comments does not proceed when already loading")
    @MainActor
    func loadCommentsSkipsWhenAlreadyLoading() async {
        // Given - Create a slow-loading scenario
        mockPostUseCase.shouldDelay = true
        mockPostUseCase.getPostCallCount = 0

        // Start first load (but don't await it)
        let firstLoadTask = Task {
            await sut.loadComments()
        }

        // Wait until the first load has definitely entered the loading state.
        for _ in 0..<100 where !sut.isLoading {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(sut.isLoading)

        // When - Try to load again while first load is in progress
        await sut.loadComments()

        // Wait for first load to complete
        await firstLoadTask.value

        // Then - Should only have called getPost once
        #expect(mockPostUseCase.getPostCallCount == 1)
        mockPostUseCase.shouldDelay = false
    }

    @Test("A second presentation loads the thread when the first presentation is cancelled")
    @MainActor
    func cancelledLoadWithAnotherPresentation() async {
        mockPostUseCase.shouldDelay = true
        mockPostUseCase.mockPost = createPostWithComments(comments: [createTestComment(id: 11)])

        let first = Task { await sut.loadComments() }
        for _ in 0..<100 where !sut.isLoading {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(sut.isLoading)
        let second = Task.immediate { await sut.loadComments() }
        first.cancel()
        await first.value
        await second.value

        #expect(sut.visibleComments.map(\.id) == [11])
        #expect(mockPostUseCase.getPostCallCount == 1)
        #expect(!sut.isLoading)
        #expect(sut.error == nil)
    }

    @Test("Refreshing comments replaces data and clears loading flag")
    @MainActor
    func refreshCommentsUpdatesThread() async {
        let firstComment = createTestComment(id: 11, level: 0)
        let secondComment = createTestComment(id: 22, level: 0)
        mockPostUseCase.postQueue = [
            createPostWithComments(comments: [firstComment]),
            createPostWithComments(comments: [secondComment])
        ]

        let viewModel = CommentsViewModel(
            postID: testPost.id,
            initialPost: nil,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: MockBookmarksUseCase())
        )

        await viewModel.loadComments()
        #expect(viewModel.comments.first?.id == 11)

        await viewModel.refreshComments()

        #expect(viewModel.comments.first?.id == 22)
        #expect(viewModel.isPostLoading == false)
        #expect(viewModel.error == nil)
    }

    @Test("Show thumbnails responds to settings notifications")
    @MainActor
    func showThumbnailsSyncsWithSettings() async throws {
        let settingsUseCase = StubSettingsUseCase(showThumbnails: false)
        let viewModel = CommentsViewModel(
            post: testPost,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: mockBookmarksUseCase)
        )

        #expect(viewModel.showThumbnails == false)

        settingsUseCase.showThumbnails = true
        try await Task.sleep(for: .milliseconds(10))

        #expect(viewModel.showThumbnails == true)
    }

    @Test("Swipe collapse threads responds to settings notifications")
    @MainActor
    func swipeCollapseThreadsSyncsWithSettings() async throws {
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true)
        let viewModel = CommentsViewModel(
            post: testPost,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: mockBookmarksUseCase)
        )

        #expect(viewModel.swipeCollapseThreads == true)

        settingsUseCase.swipeCollapseThreads = false
        try await Task.sleep(for: .milliseconds(10))

        #expect(viewModel.swipeCollapseThreads == false)
    }

    @Test("Next comment button visibility responds to settings notifications")
    @MainActor
    func showNextCommentButtonSyncsWithSettings() async throws {
        let settingsUseCase = StubSettingsUseCase(showThumbnails: true)
        let viewModel = CommentsViewModel(
            post: testPost,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: BookmarksController(bookmarksUseCase: mockBookmarksUseCase)
        )

        #expect(viewModel.showNextCommentButton == true)

        settingsUseCase.showNextCommentButton = false
        try await Task.sleep(for: .milliseconds(10))

        #expect(viewModel.showNextCommentButton == false)
    }

    @Test("Bookmark notifications update local post state")
    @MainActor
    func bookmarkNotificationsUpdatePostState() async {
        var unbookmarkedPost = testPost
        unbookmarkedPost.isBookmarked = false
        let viewModel = CommentsViewModel(
            post: unbookmarkedPost,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController
        )

        #expect(viewModel.post?.isBookmarked == false)

        NotificationCenter.default.post(
            name: .bookmarksDidChange,
            object: nil,
            userInfo: ["postId": unbookmarkedPost.id, "isBookmarked": true]
        )
        await Task.yield()
        #expect(viewModel.post?.isBookmarked == true)

        NotificationCenter.default.post(
            name: .bookmarksDidChange,
            object: nil,
            userInfo: ["postId": unbookmarkedPost.id + 1, "isBookmarked": false]
        )
        await Task.yield()
        #expect(viewModel.post?.isBookmarked == true)

        NotificationCenter.default.post(
            name: .bookmarksDidChange,
            object: nil,
            userInfo: ["postId": unbookmarkedPost.id, "isBookmarked": false]
        )
        await Task.yield()
        #expect(viewModel.post?.isBookmarked == false)
    }

    // MARK: - Voting Tests

    @Test("Upvoting post updates state correctly", arguments: [
        (initial: false, upvote: true, expectedUpvoted: true, expectedScoreDelta: 1)
    ])
    @MainActor
    func voteOnPost(initial: Bool, upvote: Bool, expectedUpvoted: Bool, expectedScoreDelta: Int) async throws {
        // Given
        guard var post = sut.post else {
            #expect(false, "Expected post to be available during voteOnPost test")
            return
        }
        post.upvoted = initial
        let initialScore = post.score
        sut.post = post

        // When
        try await sut.voteOnPost(upvote: upvote)

        // Then
        #expect(sut.post?.upvoted == expectedUpvoted)
        #expect(sut.post?.score == initialScore + expectedScoreDelta)
        #expect(mockVoteUseCase.upvotePostCalled)
    }

    @Test("Failed vote on post reverts changes")
    @MainActor
    func voteOnPostFailureRevertsChanges() async {
        // Given
        mockVoteUseCase.shouldThrowError = true
        guard let initialPost = sut.post else {
            #expect(false, "Expected post to be available during voteOnPostFailureRevertsChanges test")
            return
        }
        let initialUpvoted = initialPost.upvoted
        let initialScore = initialPost.score

        // When & Then
        await #expect(throws: MockError.self) {
            try await sut.voteOnPost(upvote: true)
        }

        #expect(sut.post?.upvoted == initialUpvoted)
        #expect(sut.post?.score == initialScore)
    }

    // MARK: - Vote / Fetch Race Tests

    @Test("Applying a vote outcome updates only vote fields")
    @MainActor
    func applyPostVoteOutcomeMergesVoteFieldsOnly() {
        // Given
        guard let current = sut.post else {
            #expect(false, "Expected post to be available")
            return
        }
        // Simulate fields a concurrent comments fetch may have refreshed.
        var currentWithRefreshedFields = current
        currentWithRefreshedFields.commentsCount = 12
        currentWithRefreshedFields.isBookmarked = true
        sut.post = currentWithRefreshedFields

        // A locally-computed outcome carries the vote state at tap time.
        var outcome = testPost
        outcome.upvoted = true
        outcome.score = current.score + 1
        outcome.voteLinks = VoteLinks(
            upvote: URL(string: "vote?id=1&how=up")!,
            unvote: URL(string: "vote?id=1&how=un")!
        )

        // When
        sut.applyPostVoteOutcome(from: outcome)

        // Then: the vote trio is adopted; unrelated fields are preserved.
        #expect(sut.post?.upvoted == true)
        #expect(sut.post?.score == current.score + 1)
        #expect(sut.post?.voteLinks?.unvote == URL(string: "vote?id=1&how=un")!)
        #expect(sut.post?.commentsCount == 12)
        #expect(sut.post?.isBookmarked == true)
    }

    @Test("Applying a vote outcome without a loaded post adopts it wholesale")
    @MainActor
    func applyPostVoteOutcomeWithoutLoadedPost() {
        // Given
        let viewModel = CommentsViewModel(
            postID: 42,
            initialPost: nil,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController
        )
        let outcome = Post(
            id: 42,
            url: URL(string: "https://example.com")!,
            title: "Test Post",
            age: "1 hour ago",
            commentsCount: 5,
            by: "testuser",
            score: 43,
            postType: .news,
            upvoted: true
        )

        // When
        viewModel.applyPostVoteOutcome(from: outcome)

        // Then
        #expect(viewModel.post?.upvoted == true)
        #expect(viewModel.post?.score == 43)
    }

    @Test("Fetching keeps an unconfirmed local upvote when the server disagrees")
    @MainActor
    func fetchKeepsUnconfirmedLocalUpvote() async throws {
        // Given: a locally-applied upvote the server has not ingested yet.
        try await sut.voteOnPost(upvote: true)
        #expect(sut.post?.upvoted == true)
        #expect(sut.post?.score == 101)

        // When the next fetch returns a snapshot that predates the vote.
        var serverSnapshot = testPost
        serverSnapshot.upvoted = false
        serverSnapshot.score = 100
        serverSnapshot.commentsCount = 8
        mockPostUseCase.mockPost = serverSnapshot
        await sut.refreshComments()

        // Then: local intent wins, anchored on the fresher score, while the
        // refreshed comment count still comes through.
        #expect(sut.post?.upvoted == true)
        #expect(sut.post?.score == 101)
        #expect(sut.post?.commentsCount == 8)
    }

    @Test("Fetching adopts server vote state once the vote is confirmed")
    @MainActor
    func fetchAdoptsConfirmedServerVoteState() async throws {
        // Given
        try await sut.voteOnPost(upvote: true)

        // When the server reflects the vote.
        var serverSnapshot = testPost
        serverSnapshot.upvoted = true
        serverSnapshot.score = 105
        mockPostUseCase.mockPost = serverSnapshot
        await sut.refreshComments()

        // Then: both sides agree and the server values pass through.
        #expect(sut.post?.upvoted == true)
        #expect(sut.post?.score == 105)
    }

    @Test("Fetching anchors the score while a pending unvote is unconfirmed")
    @MainActor
    func fetchAnchorsPendingLocalUnvote() async {
        // Given: a previously-upvoted post whose unvote landed locally only.
        var initiallyUpvoted = testPost
        initiallyUpvoted.upvoted = true
        initiallyUpvoted.score = 102
        let viewModel = CommentsViewModel(
            post: initiallyUpvoted,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController
        )
        var reverted = initiallyUpvoted
        reverted.upvoted = false
        reverted.score = 101
        viewModel.applyPostVoteOutcome(from: reverted)
        #expect(viewModel.post?.upvoted == false)

        // When the next fetch returns a snapshot that predates the unvote.
        var serverSnapshot = initiallyUpvoted
        serverSnapshot.commentsCount = 9
        mockPostUseCase.mockPost = serverSnapshot
        await viewModel.refreshComments()

        // Then: the local unvote survives and the stale +1 is removed.
        #expect(viewModel.post?.upvoted == false)
        #expect(viewModel.post?.score == 101)
        #expect(viewModel.post?.commentsCount == 9)
    }

    @Test("A failed comment vote reverts the optimistic upvoted state")
    @MainActor
    func commentUpvoteThroughVotingViewModelRevertsOnError() async {
        let comment = createTestComment(id: 1, upvoted: false)
        mockPostUseCase.mockPost = createPostWithComments(comments: [comment])
        await sut.loadComments()

        let provider = StubCommentVotingStateProvider()
        provider.errorToThrow = MockError.testError
        let votingViewModel = VotingViewModel(
            votingStateProvider: StubVotingStateProvider(),
            commentVotingStateProvider: provider,
            authenticationUseCase: StubAuthenticationUseCase()
        )
        let post = sut.post ?? testPost

        await votingViewModel.upvote(comment: sut.comment(withID: 1)!, in: post) { updated in
            sut.replace(comment: updated)
        }

        #expect(
            sut.visibleComments.first(where: { $0.id == 1 })?.upvoted == false,
            "A failed vote must leave the visible projection un-upvoted"
        )
    }

    // MARK: - Comment Visibility Tests

    @Suite("Comment Visibility")
    @MainActor
    struct CommentVisibilityTests {
        let mockPostUseCase: MockPostUseCase
        let mockCommentUseCase: MockCommentUseCase
        let mockVoteUseCase: MockVoteUseCase
        let mockBookmarksUseCase: MockBookmarksUseCase
        let testPost: Post
        let sut: CommentsViewModel

        init() {
            mockPostUseCase = MockPostUseCase()
            mockCommentUseCase = MockCommentUseCase()
            mockVoteUseCase = MockVoteUseCase()
            mockBookmarksUseCase = MockBookmarksUseCase()

            testPost = Post(
                id: 1,
                url: URL(string: "https://example.com")!,
                title: "Test",
                age: "1h",
                commentsCount: 0,
                by: "user",
                score: 0,
                postType: .news,
                upvoted: false,
            )

            sut = CommentsViewModel(
                post: testPost,
                postUseCase: mockPostUseCase,
                commentUseCase: mockCommentUseCase,
                voteUseCase: mockVoteUseCase,
                settingsUseCase: StubSettingsUseCase(showThumbnails: true),
                bookmarksController: BookmarksController(bookmarksUseCase: mockBookmarksUseCase)
            )
        }

        private func createTestComment(id: Int, level: Int = 0) -> Domain.Comment {
            Domain.Comment(
                id: id,
                age: "1 hour ago",
                text: "Test comment \(id)",
                by: "user\(id)",
                level: level,
                upvoted: false,
                visibility: Domain.CommentVisibilityType.visible,
            )
        }

        private func createPostWithComments(comments: [Domain.Comment]) -> Post {
            var post = testPost
            post.comments = comments.isEmpty ? nil : comments
            return post
        }

        @Test("Flagged placeholder starts collapsed and reveals its replies")
        @MainActor
        func flaggedPlaceholderStartsCollapsed() async {
            let flaggedComment = Domain.Comment(
                id: 1,
                age: "1 hour ago",
                text: "[flagged]",
                by: "flagged-user",
                isFlagged: true,
                level: 1,
                upvoted: false,
                visibility: .compact,
            )
            let reply = createTestComment(id: 2, level: 2)
            mockPostUseCase.mockPost = createPostWithComments(comments: [flaggedComment, reply])

            await sut.loadComments()

            #expect(sut.visibleComments.map(\.id) == [flaggedComment.id])
            #expect(sut.isCommentCollapsed(withID: flaggedComment.id))

            sut.toggleCommentVisibility(flaggedComment)

            #expect(sut.visibleComments.map(\.id) == [flaggedComment.id, reply.id])
        }

        @Test("Toggle uses indexed subtree bounds without hiding following siblings")
        @MainActor
        func toggleUsesIndexedSubtreeBounds() async {
            let parentComment = createTestComment(id: 1, level: 0)
            let childComment = createTestComment(id: 2, level: 1)
            let grandchildComment = createTestComment(id: 3, level: 2)
            let siblingComment = createTestComment(id: 4, level: 0)

            mockPostUseCase.mockPost = createPostWithComments(
                comments: [parentComment, childComment, grandchildComment, siblingComment]
            )

            await sut.loadComments()

            let loadedParent = sut.comments.first(where: { $0.id == 1 })!
            let loadedSibling = sut.comments.first(where: { $0.id == 4 })!

            sut.toggleCommentVisibility(loadedParent)

            // Re-fetch owned copy since Comment is now a value type.
            let toggledParent = sut.comments.first(where: { $0.id == 1 })!
            #expect(toggledParent.visibility == .compact)
            #expect(loadedSibling.visibility == .visible)
            #expect(!sut.isCommentCollapsed(withID: loadedSibling.id))
            #expect(sut.visibleComments.map(\.id) == [1, 4])
        }

        @Test("Toggle by ID resolves current loaded comment")
        @MainActor
        func toggleByIDResolvesCurrentComment() async {
            let parentComment = createTestComment(id: 1, level: 0)
            let childComment = createTestComment(id: 2, level: 1)
            mockPostUseCase.mockPost = createPostWithComments(comments: [parentComment, childComment])

            await sut.loadComments()

            let staleParent = createTestComment(id: 1, level: 0)

            sut.toggleCommentVisibility(staleParent)

            // Re-fetch owned copy since Comment is now a value type.
            let toggledParent = sut.comments.first(where: { $0.id == 1 })!
            #expect(toggledParent.visibility == .compact)
            #expect(staleParent.visibility == .visible)
            #expect(sut.isCommentCollapsed(withID: toggledParent.id))
            #expect(sut.visibleComments.map(\.id) == [1])

            let reverted = sut.toggleCommentVisibility(withID: 1)

            #expect(reverted?.id == toggledParent.id)
            let expandedParent = sut.comments.first(where: { $0.id == 1 })!
            #expect(expandedParent.visibility == .visible)
            #expect(!sut.isCommentCollapsed(withID: expandedParent.id))
            #expect(sut.visibleComments.map(\.id) == [1, 2])
            #expect(sut.toggleCommentVisibility(withID: 999) == nil)
        }

        @Test("A swipe targets the visible root and a hidden reply can't reopen it")
        func swipeTargetsVisibleThreadRoot() async {
            let rootComment = createTestComment(id: 1, level: 0)
            let childComment1 = createTestComment(id: 2, level: 1)
            let childComment2 = createTestComment(id: 3, level: 2)
            mockPostUseCase.mockPost = createPostWithComments(comments: [rootComment, childComment1, childComment2])
            await sut.loadComments()

            #expect(sut.threadRoot(forCommentID: 3) == rootComment)
            sut.toggleCommentVisibility(withID: 1)
            #expect(sut.visibleComments.map(\.id) == [1])
            #expect(sut.threadRoot(forCommentID: 1)?.visibility == .compact)
            #expect(sut.threadRoot(forCommentID: 3) == nil)
            #expect(sut.threadRoot(forCommentID: 999) == nil)
            #expect(sut.comment(withID: 2) == childComment1)
            #expect(sut.comment(withID: 3) == childComment2)

            await sut.refreshComments()
            #expect(sut.threadRoot(forCommentID: 1)?.visibility == .compact)
            #expect(sut.visibleComments.map(\.id) == [1])
            sut.toggleCommentVisibility(withID: 1)
            #expect(sut.visibleComments == [rootComment, childComment1, childComment2])
        }

        @Test("Reveal comment shows hidden ancestors")
        @MainActor
        func revealCommentUnhidesAncestors() async {
            // Given - Comment chain with collapsed ancestors
            let rootComment = createTestComment(id: 1, level: 0)
                .withVisibility(.compact)
            let childComment = createTestComment(id: 2, level: 1)
                .withVisibility(.hidden)
            let grandchildComment = createTestComment(id: 3, level: 2)
                .withVisibility(.hidden)

            let post = createPostWithComments(comments: [rootComment, childComment, grandchildComment])
            mockPostUseCase.mockPost = post

            await sut.loadComments()

            // When
            let revealed = sut.revealComment(withId: 3)

            // Then
            #expect(revealed)
            let loadedRoot = sut.comments.first(where: { $0.id == 1 })!
            let loadedChild = sut.comments.first(where: { $0.id == 2 })!
            let loadedGrandchild = sut.comments.first(where: { $0.id == 3 })!

            #expect(loadedRoot.visibility == .visible)
            #expect(loadedChild.visibility == .visible)
            #expect(loadedGrandchild.visibility == .visible)
            #expect(!sut.isCommentCollapsed(withID: loadedRoot.id))
            #expect(sut.visibleComments.contains(where: { $0.id == 3 }))
        }

        @Test("Nested collapsed child stays collapsed after parent collapse and expand")
        @MainActor
        func nestedCollapsedChildPersistsThroughParentToggle() async {
            let rootComment = createTestComment(id: 1, level: 0)
            let childComment = createTestComment(id: 2, level: 1)
            let grandchildComment = createTestComment(id: 3, level: 2)

            mockPostUseCase.mockPost = createPostWithComments(comments: [rootComment, childComment, grandchildComment])

            await sut.loadComments()

            let loadedRoot = sut.comments.first(where: { $0.id == 1 })!
            let loadedChild = sut.comments.first(where: { $0.id == 2 })!

            sut.toggleCommentVisibility(loadedChild)
            #expect(sut.visibleComments.map(\.id) == [1, 2])

            sut.toggleCommentVisibility(loadedRoot)
            #expect(sut.visibleComments.map(\.id) == [1])

            sut.toggleCommentVisibility(loadedRoot)
            #expect(sut.visibleComments.map(\.id) == [1, 2])
            #expect(sut.isCommentCollapsed(withID: 2))
        }

        @Test("Next visible thread skips descendants")
        @MainActor
        func nextVisibleThreadID() async {
            let firstRoot = createTestComment(id: 1, level: 0)
            let child = createTestComment(id: 2, level: 1)
            let secondRoot = createTestComment(id: 3, level: 0)
            mockPostUseCase.mockPost = createPostWithComments(comments: [firstRoot, child, secondRoot])

            await sut.loadComments()

            #expect(sut.nextVisibleThreadID(after: nil) == 1)
            #expect(sut.nextVisibleThreadID(after: 1) == 3)
            #expect(sut.nextVisibleThreadID(after: 2) == 3)
            #expect(sut.nextVisibleThreadID(after: 3) == nil)
        }

        @Test("The separator stays with the following thread as replies disappear")
        func rootSeparatorStaysWithFollowingThread() async {
            let firstRoot = createTestComment(id: 1, level: 0)
            let child = createTestComment(id: 2, level: 1)
            let secondRoot = createTestComment(id: 3, level: 0)
            mockPostUseCase.mockPost = createPostWithComments(comments: [firstRoot, child, secondRoot])

            await sut.loadComments()

            #expect(!sut.showsRootSeparator(beforeCommentID: 1))
            #expect(!sut.showsRootSeparator(beforeCommentID: 2))
            #expect(sut.showsRootSeparator(beforeCommentID: 3))
            #expect(!sut.showsRootSeparator(beforeCommentID: 999))
            let position = sut.originalIndex(ofCommentID: 3)
            #expect(position == 2)

            sut.toggleCommentVisibility(withID: 1)

            #expect(sut.visibleComments.map(\.id) == [1, 3])
            #expect(!sut.showsRootSeparator(beforeCommentID: 1))
            #expect(sut.showsRootSeparator(beforeCommentID: 3))
            #expect(sut.originalIndex(ofCommentID: 3) == position)
        }
    }

    // MARK: - Comment Submission Tests

    @MainActor
    private func loadComments(into viewModel: CommentsViewModel, comments: [Domain.Comment]) async {
        mockPostUseCase.mockPost = createPostWithComments(comments: comments)
        await viewModel.loadComments()
    }

    @Test("Top-level insertion appends after existing comments")
    @MainActor
    func insertTopLevelComment() async {
        await loadComments(into: sut, comments: createTestComments())
        let revisionBefore = sut.visibleRevision
        let countBefore = sut.post?.commentsCount
        let voteLinks = VoteLinks(
            upvote: URL(string: "vote?id=100&how=up")!,
            unvote: URL(string: "vote?id=100&how=un")!
        )

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 100,
            parentID: testPost.id,
            author: "alice",
            htmlText: "<p>server html</p>",
            createdAt: Date(),
            upvoted: true,
            voteLinks: voteLinks
        ))

        #expect(inserted?.level == 0)
        #expect(inserted?.age == "just now")
        #expect(inserted?.text == "<p>server html</p>", "Server HTML, not the draft, becomes the text")
        #expect(inserted?.upvoted == true)
        #expect(inserted?.voteLinks == voteLinks)
        #expect(sut.comments.map(\.id) == [1, 2, 3, 4, 5, 100])
        #expect(sut.visibleComments.map(\.id).last == 100)
        #expect(sut.visibleRevision > revisionBefore)
        #expect(sut.post?.commentsCount == countBefore.map { $0 + 1 })
        #expect(sut.post?.comments?.map(\.id) == sut.comments.map(\.id), "post.comments stays synchronised")
    }

    @Test("Submitted comments without vote markup still show the default upvoted state")
    @MainActor
    func insertCommentWithoutVoteMetadataDefaultsUpvoted() async {
        await loadComments(into: sut, comments: createTestComments())

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 101,
            parentID: testPost.id,
            author: "alice",
            htmlText: "comment without vote markup",
            createdAt: Date()
        ))

        #expect(inserted?.upvoted == true)
        #expect(inserted?.voteLinks == nil)
    }

    @Test("Top-level insertion with only synthetic story text keeps it first")
    @MainActor
    func insertTopLevelWithSyntheticOnly() async {
        var mockPost = testPost
        mockPost.comments = [createTestComment(id: -1, level: 0)]
        mockPost.commentsCount = 0
        mockPostUseCase.mockPost = mockPost
        await sut.loadComments()

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 100,
            parentID: testPost.id,
            author: "alice",
            htmlText: "hello",
            createdAt: Date()
        ))

        #expect(inserted != nil)
        #expect(sut.comments.map(\.id) == [-1, 100])
        #expect(sut.post?.commentsCount == 1, "The synthetic story-text row is excluded from the count")
    }

    @Test("Reply insertion becomes the first child of its parent")
    @MainActor
    func insertReplyAtTopOfThread() async {
        await loadComments(into: sut, comments: createTestComments())

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 200,
            parentID: 3,
            author: "alice",
            htmlText: "reply",
            createdAt: Date()
        ))

        #expect(inserted?.level == 2, "Reply level is parent level + 1")
        #expect(sut.comments.map(\.id) == [1, 2, 3, 200, 4, 5])
    }

    @Test("Reply to a trailing parent appends at the array end")
    @MainActor
    func insertReplyAtEnd() async {
        await loadComments(into: sut, comments: createTestComments())

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 200,
            parentID: 5,
            author: "alice",
            htmlText: "reply",
            createdAt: Date()
        ))

        #expect(inserted?.level == 1)
        #expect(sut.comments.map(\.id) == [1, 2, 3, 4, 5, 200])
    }

    @Test("Reply insertion expands the parent and preserves other collapse state")
    @MainActor
    func insertReplyRevealsParent() async {
        await loadComments(into: sut, comments: createTestComments())
        // Collapse 3 (hiding its child 4) and 5.
        _ = sut.toggleCommentVisibility(withID: 3)
        _ = sut.toggleCommentVisibility(withID: 5)
        #expect(sut.visibleComments.map(\.id) == [1, 2, 3, 5])

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 200,
            parentID: 3,
            author: "alice",
            htmlText: "reply",
            createdAt: Date()
        ))

        #expect(inserted != nil)
        #expect(sut.visibleComments.map(\.id) == [1, 2, 3, 200, 4, 5], "The revealed parent's newest reply appears first")
        #expect(sut.isCommentCollapsed(withID: 5), "Unrelated collapsed branches remain collapsed")
    }

    @Test("Inserting a duplicate server id is idempotent")
    @MainActor
    func insertDuplicateIsIdempotent() async {
        await loadComments(into: sut, comments: createTestComments())
        let first = sut.insertSubmittedComment(SubmittedComment(
            id: 100, parentID: testPost.id, author: "alice", htmlText: "one", createdAt: Date()
        ))
        let countAfterFirst = sut.post?.commentsCount
        let idsAfterFirst = sut.comments.map(\.id)

        let second = sut.insertSubmittedComment(SubmittedComment(
            id: 100, parentID: testPost.id, author: "alice", htmlText: "one", createdAt: Date()
        ))

        #expect(first?.id == 100)
        #expect(second?.id == 100)
        #expect(sut.comments.map(\.id) == idsAfterFirst)
        #expect(sut.post?.commentsCount == countAfterFirst, "Count increments exactly once")
    }

    @Test("Missing parent does not invent a placement")
    @MainActor
    func insertWithMissingParentFails() async {
        await loadComments(into: sut, comments: createTestComments())
        let countBefore = sut.post?.commentsCount
        let idsBefore = sut.comments.map(\.id)

        let inserted = sut.insertSubmittedComment(SubmittedComment(
            id: 200, parentID: 999, author: "alice", htmlText: "reply", createdAt: Date()
        ))

        #expect(inserted == nil)
        #expect(sut.comments.map(\.id) == idsBefore)
        #expect(sut.post?.commentsCount == countBefore)
    }

    @Test("Submitting passes request and baseline child ids to the use case")
    func submitCommentDelegates() async throws {
        let tree = [
            createTestComment(id: 1, level: 0),
            createTestComment(id: 2, level: 1),
            createTestComment(id: 3, level: 2),
            createTestComment(id: 4, level: 2),
            createTestComment(id: 5, level: 0),
        ]
        await loadComments(into: sut, comments: tree)

        let outcome = try await sut.submitComment(parentID: 2, text: "hello", author: "alice")

        guard case .confirmed = outcome else {
            Issue.record("Expected mock's default confirmed outcome")
            return
        }
        let request = mockCommentUseCase.submitCalls.first
        #expect(request?.storyID == testPost.id)
        #expect(request?.parentID == 2)
        #expect(request?.expectedAuthor == "alice")
        #expect(request?.text == "hello")
        #expect(mockCommentUseCase.submitBaselines.first == [3, 4])
    }

    @Test("Remember only manual choices, even after revealing a reply and changing another thread")
    @MainActor
    func rememberedThreads() async {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = CollapsedThreadsStore(file: file)
        let model = CommentsViewModel(
            postID: testPost.id,
            postUseCase: mockPostUseCase,
            commentUseCase: mockCommentUseCase,
            voteUseCase: mockVoteUseCase,
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: bookmarksController,
            collapsedThreads: store
        )
        let root = createTestComment(id: 10)
        let child = createTestComment(id: 11, level: 1)
        let flagged = createTestComment(id: 20).withVisibility(.compact)
        let sibling = createTestComment(id: 30)
        mockPostUseCase.mockPost = createPostWithComments(comments: [root, child, flagged, sibling])
        await model.loadComments()
        model.toggleCommentVisibility(root)
        #expect(model.revealComment(withId: child.id))
        #expect(model.visibleComments.map(\.id) == [10, 11, 20, 30])
        model.toggleCommentVisibility(sibling)
        #expect(await store.choices(for: testPost.id) == [10: true, 30: true])
        model.toggleCommentVisibility(flagged)
        mockPostUseCase.mockPost = createPostWithComments(comments: [
            root, child, createTestComment(id: 12, level: 1), flagged,
            createTestComment(id: 21, level: 1), createTestComment(id: 40)
        ])
        await model.refreshComments()
        #expect(model.visibleComments.map(\.id) == [10, 20, 21, 40])
        #expect(!model.isCommentCollapsed(withID: sibling.id))
        #expect(await store.choices(for: testPost.id)[20] == false)
    }

    @Test("Keep the last 200 edited stories across launches and apply rapid changes in order")
    func threadHistoryLimit() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("bad JSON".utf8).write(to: file)
        let store = CollapsedThreadsStore(file: file)
        #expect(await store.choices(for: 1).isEmpty)
        for storyID in 1 ... 200 {
            store.setCollapsed(true, commentID: 10, storyID: storyID)
        }
        store.setCollapsed(false, commentID: 10, storyID: 1)
        store.setCollapsed(true, commentID: 11, storyID: 1)
        store.setCollapsed(true, commentID: 12, storyID: 201)
        #expect(await store.choices(for: 1) == [10: false, 11: true])
        let reopened = CollapsedThreadsStore(file: file)
        #expect(await reopened.choices(for: 2).isEmpty)
        #expect(await reopened.choices(for: 3) == [10: true])
        #expect(await reopened.choices(for: 201) == [12: true])
    }

    // MARK: - Helper Methods

    private func createTestComments() -> [Domain.Comment] {
        [
            createTestComment(id: 1, level: 0),
            createTestComment(id: 2, level: 1),
            createTestComment(id: 3, level: 1),
            createTestComment(id: 4, level: 2),
            createTestComment(id: 5, level: 0),
        ]
    }

    private func createTestComment(id: Int, level: Int = 0, upvoted: Bool = false) -> Domain.Comment {
        Domain.Comment(
            id: id,
            age: "1 hour ago",
            text: "Test comment \(id)",
            by: "user\(id)",
            level: level,
            upvoted: upvoted,
            visibility: Domain.CommentVisibilityType.visible,
        )
    }

    private func createPostWithComments(comments: [Domain.Comment]) -> Post {
        var post = testPost
        post.comments = comments.isEmpty ? nil : comments
        return post
    }
}

@Suite("CommentsViewModel async post resolution history")
@MainActor
struct CommentsViewModelAsyncPostHistoryTests {
    private func makePost(id: Int) -> Post {
        Post(
            id: id,
            url: URL(string: "https://example.com/\(id)")!,
            title: "Resolved Post \(id)",
            age: "1 hour ago",
            commentsCount: 3,
            by: "author",
            score: 12,
            postType: .news,
            upvoted: false
        )
    }

    @Test("A resolved link records one visit, and later refreshes do not record again")
    func resolvedPostRecordsOnce() async throws {
        let post = makePost(id: 501)
        let postUseCase = MockPostUseCase()
        postUseCase.mockPost = post
        let historyUseCase = MockHistoryUseCase()
        let viewModel = CommentsViewModel(
            postID: post.id,
            initialPost: nil,
            postUseCase: postUseCase,
            commentUseCase: MockCommentUseCase(),
            voteUseCase: MockVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: MockBookmarksUseCase()),
            historyController: HistoryController(historyUseCase: historyUseCase)
        )

        await viewModel.loadComments()
        await viewModel.recordResolvedLinkVisit()
        #expect(await historyUseCase.waitUntilRecordedCount(1))
        let recorded = await historyUseCase.recordedPosts()
        #expect(recorded.map(\.id) == [post.id])
        #expect(recorded.first?.title == post.title)

        await viewModel.refreshComments()
        try await Task.sleep(for: .milliseconds(30))
        #expect(historyUseCase.recordedCount == 1)
    }

    @Test("A post already supplied by list navigation is not re-recorded when comments refresh")
    func initialPostIsNotRecordedByCommentsResolution() async throws {
        let post = makePost(id: 502)
        let postUseCase = MockPostUseCase()
        postUseCase.mockPost = post
        let historyUseCase = MockHistoryUseCase()
        let viewModel = CommentsViewModel(
            post: post,
            postUseCase: postUseCase,
            commentUseCase: MockCommentUseCase(),
            voteUseCase: MockVoteUseCase(),
            settingsUseCase: StubSettingsUseCase(showThumbnails: true),
            bookmarksController: BookmarksController(bookmarksUseCase: MockBookmarksUseCase()),
            historyController: HistoryController(historyUseCase: historyUseCase)
        )

        await viewModel.loadComments()
        try await Task.sleep(for: .milliseconds(30))
        #expect(historyUseCase.recordedCount == 0)
    }
}

final class MockHistoryUseCase: HistoryUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var posts: [Post] = []
    private var count = 0

    func historyItems() async -> [HistoryItem] {
        lock.withLock { posts.map { HistoryItem(post: $0, openedAt: Date(timeIntervalSince1970: 1)) } }
    }

    func recordVisit(post: Post) async {
        lock.withLock {
            count += 1
            posts.removeAll { $0.id == post.id }
            posts.insert(post, at: 0)
        }
    }

    func removeHistory(id: Int) async {
        lock.withLock { posts.removeAll { $0.id == id } }
    }

    func clearHistory() async {
        lock.withLock {
            posts.removeAll()
            count = 0
        }
    }

    var recordedCount: Int { lock.withLock { count } }

    func recordedPosts() async -> [Post] {
        lock.withLock { posts }
    }

    func waitUntilRecordedCount(_ target: Int, timeout: Duration = .seconds(2)) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while lock.withLock({ count }) < target {
            if ContinuousClock.now >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }
}

// MARK: - Mock Classes

final class MockPostUseCase: PostUseCase, @unchecked Sendable {
    var mockPost: Post?
    var shouldThrowError = false
    var shouldDelay = false
    var getPostCallCount = 0
    var postQueue: [Post] = []

    func getPost(id: Int) async throws -> Post {
        getPostCallCount += 1
        if shouldDelay {
            try await Task.sleep(for: .milliseconds(100))
        }
        if shouldThrowError {
            throw MockError.testError
        }
        if !postQueue.isEmpty {
            return postQueue.removeFirst()
        }
        return mockPost ?? Post(
            id: id,
            url: URL(string: "https://example.com")!,
            title: "Mock Post",
            age: "1 hour ago",
            commentsCount: 0,
            by: "mockuser",
            score: 0,
            postType: .news,
            upvoted: false,
        )
    }

    func getPosts(type _: PostType, page _: Int, nextId _: Int?) async throws -> [Post] {
        []
    }
}

final class MockCommentUseCase: CommentUseCase, @unchecked Sendable {
    var submitCalls: [CommentSubmissionRequest] = []
    var submitBaselines: [Set<Int>] = []
    var submitOutcome: CommentSubmissionOutcome = .confirmed(
        SubmittedComment(
            id: 9_000_001,
            parentID: 0,
            author: "fixture-user",
            htmlText: "<p>fixture server html</p>",
            createdAt: Date(timeIntervalSince1970: 1_787_313_122)
        )
    )
    var submitError: Error?
    var reconcileCalls: [CommentSubmissionAttempt] = []
    var reconcileResult: SubmittedComment?

    func getComments(for _: Post) async throws -> [Domain.Comment] {
        []
    }

    func submitComment(
        _ request: CommentSubmissionRequest,
        baselineChildIDs: Set<Int>
    ) async throws -> CommentSubmissionOutcome {
        submitCalls.append(request)
        submitBaselines.append(baselineChildIDs)
        if let submitError {
            throw submitError
        }
        return submitOutcome
    }

    func reconcileComment(
        _ attempt: CommentSubmissionAttempt
    ) async throws -> SubmittedComment? {
        reconcileCalls.append(attempt)
        return reconcileResult
    }
}

final class MockBookmarksUseCase: BookmarksUseCase, @unchecked Sendable {
    var posts: [Post] = []
    var toggleCalls: [Int] = []
    var shouldThrow = false

    func bookmarkedIDs() async -> Set<Int> {
        Set(posts.map(\.id))
    }

    func bookmarkedPosts() async -> [Post] {
        posts
    }

    @discardableResult
    func toggleBookmark(post: Post) async throws -> Bool {
        toggleCalls.append(post.id)
        if shouldThrow {
            throw MockError.testError
        }
        if let index = posts.firstIndex(where: { $0.id == post.id }) {
            posts.remove(at: index)
            return false
        } else {
            var mutablePost = post
            mutablePost.isBookmarked = true
            posts.append(mutablePost)
            return true
        }
    }
}

final class MockVoteUseCase: VoteUseCase, @unchecked Sendable {
    var upvotePostCalled = false
    var upvoteCommentCalled = false
    var shouldThrowError = false

    func upvote(post _: Post) async throws {
        upvotePostCalled = true
        if shouldThrowError {
            throw MockError.testError
        }
    }

    func upvote(comment _: Domain.Comment, for _: Post) async throws {
        upvoteCommentCalled = true
        if shouldThrowError {
            throw MockError.testError
        }
    }

    func unvote(post _: Post) async throws {
        if shouldThrowError {
            throw MockError.testError
        }
    }

    func unvote(comment _: Domain.Comment, for _: Post) async throws {
        if shouldThrowError {
            throw MockError.testError
        }
    }
}

final class StubSettingsUseCase: SettingsUseCase, @unchecked Sendable {
    var safariReaderMode: Bool = false
    var linkBrowserMode: LinkBrowserMode = .inAppBrowser
    private var storedShowThumbnails: Bool
    private var storedRememberFeedCategory: Bool = false
    private var storedLastFeedCategory: PostType?
    var textSize: TextSize = .medium
    var tapToOpen: TapToOpen = .comments
    var compactFeedDesign: Bool = false
    var readPostsDisplay: ReadPostsDisplay = .dim
    private var storedSwipeCollapseThreads: Bool = true
    private var storedShowNextCommentButton: Bool = true

    init(showThumbnails: Bool) {
        storedShowThumbnails = showThumbnails
    }

    var showThumbnails: Bool {
        get { storedShowThumbnails }
        set {
            storedShowThumbnails = newValue
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    var swipeCollapseThreads: Bool {
        get { storedSwipeCollapseThreads }
        set {
            storedSwipeCollapseThreads = newValue
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        }
    }

    var showNextCommentButton: Bool {
        get { storedShowNextCommentButton }
        set {
            storedShowNextCommentButton = newValue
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

    func clearCache() async {}

    func cacheUsageBytes() async -> Int64 { 0 }
}

final class StubAuthenticationUseCase: AuthenticationUseCase, @unchecked Sendable {
    func authenticate(username _: String, password _: String) async throws {}
    func logout() async throws {}
    func isAuthenticated() async -> Bool { false }
    func getCurrentUser() async -> User? { nil }
}

final class StubVotingStateProvider: VotingStateProvider, @unchecked Sendable {
    func votingState(for item: any Votable) -> VotingState {
        VotingState(
            isUpvoted: item.upvoted,
            score: (item as? any ScoredVotable)?.score,
            canVote: item.voteLinks?.upvote != nil,
            canUnvote: item.voteLinks?.unvote != nil
        )
    }

    func upvote(item _: any Votable) async throws {}
    func unvote(item _: any Votable) async throws {}
}

final class StubCommentVotingStateProvider: CommentVotingStateProvider, @unchecked Sendable {
    var upvoteCalls: [Int] = []
    var errorToThrow: Error?

    func upvoteComment(_ comment: Domain.Comment, for _: Post) async throws {
        upvoteCalls.append(comment.id)
        if let errorToThrow {
            throw errorToThrow
        }
    }

    func unvoteComment(_ comment: Domain.Comment, for _: Post) async throws {}
}

enum MockError: Error {
    case testError
}

// Helper function to create test comment outside of struct
private func createTestComment(id: Int, level: Int = 0, upvoted: Bool = false) -> Domain.Comment {
    Domain.Comment(
        id: id,
        age: "1 hour ago",
        text: "Test comment \(id)",
        by: "user\(id)",
        level: level,
        upvoted: upvoted,
        visibility: .visible,
    )
}

extension CommentsViewModelTests {
    @MainActor
    @Test("A late vote update preserves current content and collapsed visibility")
    func voteUpdatePreservesCurrentComment() async throws {
        let original = createTestComment(id: 1)
        mockPostUseCase.mockPost = createPostWithComments(comments: [original])
        await sut.loadComments()
        let newer = Domain.Comment(id: 1, age: "now", text: "Updated server text", by: "user1", level: 0, upvoted: false)
        mockPostUseCase.mockPost = createPostWithComments(comments: [newer])
        await sut.refreshComments()
        _ = sut.toggleCommentVisibility(withID: 1)
        let current = try #require(sut.comment(withID: 1))
        sut.replace(comment: original.with(upvoted: true))
        let result = try #require(sut.comment(withID: 1))
        #expect(result.upvoted)
        #expect(result.text == newer.text)
        #expect(result.age == newer.age)
        #expect(result.visibility == current.visibility)
    }

    @MainActor
    @Test("A generic bookmark refresh annotates the currently resolved story")
    func genericBookmarkRefreshAnnotatesStory() async {
        await sut.loadComments()
        mockBookmarksUseCase.posts = [testPost]
        await sut.refreshBookmarkAnnotations()
        #expect(sut.post?.isBookmarked == true)
        mockBookmarksUseCase.posts = []
        await sut.refreshBookmarkAnnotations()
        #expect(sut.post?.isBookmarked == false)
    }

    @MainActor
    @Test("Loading a cached thread for a missing target comment refreshes from the server")
    func loadCommentsEnsuringCommentRefreshesStaleCache() async {
        mockPostUseCase.mockPost = createPostWithComments(comments: [createTestComment(id: 1)])
        await sut.loadComments()
        #expect(mockPostUseCase.getPostCallCount == 1)
        #expect(sut.comment(withID: 2) == nil)

        mockPostUseCase.mockPost = createPostWithComments(comments: [createTestComment(id: 1), createTestComment(id: 2)])
        await sut.loadComments(ensuringCommentID: 2)

        #expect(mockPostUseCase.getPostCallCount == 2)
        #expect(sut.comment(withID: 2)?.id == 2)
    }

    @MainActor
    @Test("Loading a cached thread for an already-present target comment reuses the cache")
    func loadCommentsEnsuringPresentCommentReusesCache() async {
        mockPostUseCase.mockPost = createPostWithComments(comments: [createTestComment(id: 1), createTestComment(id: 2)])
        await sut.loadComments()
        #expect(mockPostUseCase.getPostCallCount == 1)

        await sut.loadComments(ensuringCommentID: 2)

        #expect(mockPostUseCase.getPostCallCount == 1)
        #expect(sut.comment(withID: 2)?.id == 2)
    }

    @MainActor
    @Test("Loading a fresh thread for an absent target comment does not fetch twice")
    func loadCommentsEnsuringMissingCommentOnFreshThreadFetchesOnce() async {
        mockPostUseCase.mockPost = createPostWithComments(comments: [createTestComment(id: 1)])

        await sut.loadComments(ensuringCommentID: 999)

        #expect(mockPostUseCase.getPostCallCount == 1)
        #expect(sut.comment(withID: 999) == nil)
    }

    @MainActor
    @Test("Waiting on an in-flight stale load refreshes once when the target comment is missing")
    func loadCommentsEnsuringCommentRefreshesAfterInFlightStaleLoad() async {
        mockPostUseCase.shouldDelay = true
        mockPostUseCase.postQueue = [
            createPostWithComments(comments: [createTestComment(id: 1)]),
            createPostWithComments(comments: [createTestComment(id: 1), createTestComment(id: 2)])
        ]

        let initialLoad = Task { await sut.loadComments() }
        for _ in 0..<100 where !sut.isLoading {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(sut.isLoading)

        let targetLoad = Task {
            await sut.loadComments(ensuringCommentID: 2)
        }

        await initialLoad.value
        await targetLoad.value

        #expect(mockPostUseCase.getPostCallCount == 2)
        #expect(sut.comment(withID: 2)?.id == 2)
    }
}
