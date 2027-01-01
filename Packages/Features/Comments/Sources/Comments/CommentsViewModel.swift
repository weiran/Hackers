//
//  CommentsViewModel.swift
//  Comments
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
public final class CommentsViewModel: @unchecked Sendable {
    public let postID: Int
    public var post: Post? {
        didSet {
            onPostUpdated?(post)
        }
    }
    public var visibleComments: [Comment] = []
    public private(set) var visibleRevision = 0
    public var showThumbnails: Bool
    public var swipeCollapseThreads: Bool
    public var showNextCommentButton: Bool
    @ObservationIgnored let composer = CommentComposerModel()

    // Callback for when comments are loaded (used for HTML parsing in the view layer)
    public var onCommentsLoaded: (([Comment]) -> Void)?
    // Callback for when post is updated
    public var onPostUpdated: ((Post?) -> Void)?

    private let postUseCase: any PostUseCase
    private let commentUseCase: any CommentUseCase
    private let voteUseCase: any VoteUseCase
    private var loadTask: Task<Void, Never>?
    private let settingsUseCase: any SettingsUseCase
    private let bookmarksController: BookmarksController
    private let historyController: HistoryController?
    private var settingsCancellable: AnyCancellable?
    private var bookmarksObservation: AnyCancellable?
    private var indexByID: [Int: Int] = [:]
    private var parentIndexByID: [Int: Int] = [:]
    private var visibleIndexByID: [Int: Int] = [:]
    private var visibleSignature: [VisibleCommentSignature] = []
    private let collapsedThreads: CollapsedThreadsStore?
    private var collapsedCommentIDs: Set<Int> = []

    private var allComments: [Comment]
    public var comments: [Comment] { allComments }
    public var isLoading: Bool { loadTask != nil }
    public private(set) var error: Error?
    public var isPostLoading: Bool { post == nil && (isLoading || error == nil) }
    private(set) var hasLoadedComments = false

    @MainActor
    public init(
        postID: Int,
        initialPost: Post? = nil,
        postUseCase: any PostUseCase = DependencyContainer.shared.getPostUseCase(),
        commentUseCase: any CommentUseCase = DependencyContainer.shared.getCommentUseCase(),
        voteUseCase: any VoteUseCase = DependencyContainer.shared.getVoteUseCase(),
        settingsUseCase: any SettingsUseCase = DependencyContainer.shared.getSettingsUseCase(),
        bookmarksController: BookmarksController? = nil,
        historyController: HistoryController? = nil,
        collapsedThreads: CollapsedThreadsStore? = nil
    ) {
        self.postID = postID
        self.collapsedThreads = collapsedThreads
        self.historyController = historyController
        post = initialPost
        allComments = initialPost?.comments ?? []
        self.postUseCase = postUseCase
        self.commentUseCase = commentUseCase
        self.voteUseCase = voteUseCase
        self.settingsUseCase = settingsUseCase
        self.bookmarksController = bookmarksController ?? DependencyContainer.shared.makeBookmarksController()
        showThumbnails = settingsUseCase.showThumbnails
        swipeCollapseThreads = settingsUseCase.swipeCollapseThreads
        showNextCommentButton = settingsUseCase.showNextCommentButton

        rebuildCommentIndexes()
        updateVisibleComments()

        settingsCancellable = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let currentThumbnails = settingsUseCase.showThumbnails
                if self.showThumbnails != currentThumbnails {
                    self.showThumbnails = currentThumbnails
                }
                let currentSwipeCollapse = settingsUseCase.swipeCollapseThreads
                if self.swipeCollapseThreads != currentSwipeCollapse {
                    self.swipeCollapseThreads = currentSwipeCollapse
                }
                let currentShowNextButton = settingsUseCase.showNextCommentButton
                if self.showNextCommentButton != currentShowNextButton {
                    self.showNextCommentButton = currentShowNextButton
                }
            }

        bookmarksObservation = NotificationCenter.default.publisher(for: .bookmarksDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self else { return }
                if let postId = notification.userInfo?["postId"] as? Int,
                   let isBookmarked = notification.userInfo?["isBookmarked"] as? Bool {
                    guard postId == self.post?.id else { return }
                    if var currentPost = self.post {
                        currentPost.isBookmarked = isBookmarked
                        self.post = currentPost
                    }
                } else {
                    Task { @MainActor [weak self] in
                        await self?.refreshBookmarkAnnotations()
                    }
                }
            }
    }

    isolated deinit {
        loadTask?.cancel()
    }

    @MainActor
    public convenience init(
        post: Post,
        postUseCase: any PostUseCase = DependencyContainer.shared.getPostUseCase(),
        commentUseCase: any CommentUseCase = DependencyContainer.shared.getCommentUseCase(),
        voteUseCase: any VoteUseCase = DependencyContainer.shared.getVoteUseCase(),
        settingsUseCase: any SettingsUseCase = DependencyContainer.shared.getSettingsUseCase(),
        bookmarksController: BookmarksController? = nil,
        historyController: HistoryController? = nil
    ) {
        self.init(
            postID: post.id,
            initialPost: post,
            postUseCase: postUseCase,
            commentUseCase: commentUseCase,
            voteUseCase: voteUseCase,
            settingsUseCase: settingsUseCase,
            bookmarksController: bookmarksController,
            historyController: historyController
        )
    }
}

extension CommentsViewModel {
    @MainActor
    public func loadComments(ensuringCommentID targetID: Int? = nil) async {
        guard !Task.isCancelled else { return }
        if let pending = loadTask {
            await pending.value
            guard !Task.isCancelled else { return }
            if let targetID, indexByID[targetID] == nil, error == nil {
                await refreshComments()
            }
        } else if hasLoadedComments, error == nil {
            if let targetID, indexByID[targetID] == nil {
                await refreshComments()
            } else {
                await refreshBookmarkAnnotations()
            }
        } else {
            await refreshComments()
        }
    }

    @MainActor
    public func refreshComments() async {
        guard !Task.isCancelled else { return }
        if let pending = loadTask {
            await pending.value
            return
        }

        // The cached thread model owns its request across changes in presentation.
        error = nil
        let request = Task { [weak self, postUseCase, postID] in
            defer { self?.loadTask = nil }
            do {
                let fetched = try await postUseCase.getPost(id: postID)
                let choices = await self?.collapsedThreads?.choices(for: fetched.id)
                try Task.checkCancellation()
                self?.applyLoadedComments(fetched, choices: choices)
                await self?.refreshBookmarkAnnotations()
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = error
            }
        }
        loadTask = request
        await request.value
    }

    private func applyLoadedComments(_ fetched: Post, choices: [Int: Bool]?) {
        var updatedPost = reconciledPost(fetched)
        updatedPost.isBookmarked = bookmarksController.isBookmarked(fetched.id)
        var comments = updatedPost.comments ?? []
        if let choices {
            collapsedCommentIDs.removeAll(keepingCapacity: true)
            for index in comments.indices {
                guard let collapsed = choices[comments[index].id] else { continue }
                comments[index] = comments[index].withVisibility(collapsed ? .compact : .visible)
            }
        }
        allComments = comments
        let replyCount = allComments.count(where: { $0.id >= 0 })
        updatedPost.commentsCount = max(updatedPost.commentsCount, replyCount)
        post = updatedPost
        rebuildCommentIndexes()
        rebuildVisibleComments(forceRevisionBump: true)
        hasLoadedComments = true
        onCommentsLoaded?(allComments)
    }

    @MainActor
    public func voteOnPost(upvote: Bool) async throws {
        guard upvote else { return }
        guard var currentPost = post else { return }

        currentPost.upvoted = true
        currentPost.score += 1
        post = currentPost

        do {
            try await voteUseCase.upvote(post: currentPost)
        } catch {
            currentPost.upvoted = false
            currentPost.score -= 1
            post = currentPost
            throw error
        }
    }

    /// Merges a locally-computed post vote outcome (the optimistic/reverted
    /// snapshot produced by `VotingViewModel`) into the loaded post without
    /// clobbering unrelated fields a concurrent comments fetch may have just
    /// refreshed, such as score drift from other readers or bookmark state.
    @MainActor
    public func applyPostVoteOutcome(from updated: Post) {
        guard var current = post, current.id == updated.id else {
            post = updated
            return
        }
        current.upvoted = updated.upvoted
        current.score = updated.score
        current.voteLinks = updated.voteLinks
        post = current
    }

    @MainActor
    public func toggleBookmark() async -> Bool {
        guard let currentPost = post else { return false }
        let newState = await bookmarksController.toggle(post: currentPost)
        var updatedPost = currentPost
        updatedPost.isBookmarked = newState
        post = updatedPost
        return newState
    }

    @MainActor
    @discardableResult
    public func revealComment(withId id: Int) -> Bool {
        guard let index = indexByID[id] else { return false }
        let targetComment = allComments[index]
        collapsedCommentIDs.remove(targetComment.id)
        allComments[index] = targetComment.withVisibility(.visible)

        if targetComment.level > 0 {
            ensureAncestorVisibility(forCommentAt: index)
        }

        updateVisibleComments()
        return true
    }

    @MainActor
    public func toggleCommentVisibility(_ comment: Comment) {
        _ = toggleCommentVisibility(withID: comment.id)
    }

    @MainActor
    @discardableResult
    public func toggleCommentVisibility(withID id: Int) -> Comment? {
        guard let index = indexByID[id] else { return nil }
        let comment = allComments[index]
        let updated: Comment
        if collapsedCommentIDs.contains(comment.id) {
            collapsedCommentIDs.remove(comment.id)
            updated = comment.withVisibility(.visible)
        } else {
            collapsedCommentIDs.insert(comment.id)
            updated = comment.withVisibility(.compact)
        }
        allComments[index] = updated
        collapsedThreads?.setCollapsed(updated.visibility == .compact, commentID: id, storyID: post?.id ?? postID)

        updateVisibleComments()
        return updated
    }

    @MainActor
    public func comment(withID id: Int) -> Comment? {
        guard let index = indexByID[id] else { return nil }
        return comments[index]
    }

    /// Writes an updated comment back into the loaded set by id, used for value-type
    /// optimistic updates (voting) where the caller cannot mutate a shared instance.
    ///
    /// Merge only vote fields into the current row so late outcomes preserve its content
    /// and collapse state. Unlike collapse/expand, a vote changes `upvoted` without
    /// changing which comments are visible. The visible-projection signature only tracks
    /// collapse state, so we must force `visibleComments` to be reassigned and
    /// `visibleRevision` bumped or the row won't re-render.
    @MainActor
    public func replace(comment updated: Comment) {
        guard let index = indexByID[updated.id], allComments.indices.contains(index) else { return }
        allComments[index] = allComments[index]
            .with(upvoted: updated.upvoted)
            .with(voteLinks: updated.voteLinks)
        rebuildVisibleComments(forceRevisionBump: true)
    }

    func refreshBookmarkAnnotations() async {
        await bookmarksController.refreshBookmarks()
        if let currentPost = post {
            post = bookmarksController.annotatedPosts(from: [currentPost]).first
        }
    }

    /// Records a visit for an HN item link that arrived without post metadata.
    /// Call after the thread has resolved a post.
    public func recordResolvedLinkVisit() async {
        guard let post, let historyController else { return }
        await historyController.recordVisit(post: post)
    }

    @MainActor
    public func visibleComment(withID id: Int) -> Comment? {
        guard let index = visibleIndexByID[id] else { return nil }
        return visibleComments[index]
    }

    @MainActor
    public func isCommentCollapsed(withID id: Int) -> Bool {
        collapsedCommentIDs.contains(id)
    }

    @MainActor
    @discardableResult
    public func hideCommentBranch(_ comment: Comment) -> Comment? {
        guard let rootComment = visibleRootComment(of: comment) else { return nil }

        toggleCommentVisibility(rootComment)
        return rootComment
    }

    @MainActor
    public func nextVisibleCommentID(after commentID: Int?) -> Int? {
        guard !visibleComments.isEmpty else { return nil }
        guard let commentID, let index = visibleIndexByID[commentID] else {
            return visibleComments.first?.id
        }

        let nextIndex = visibleComments.index(after: index)
        guard nextIndex < visibleComments.endIndex else { return nil }
        return visibleComments[nextIndex].id
    }

    @MainActor
    public func hasNextVisibleComment(after commentID: Int?) -> Bool {
        nextVisibleCommentID(after: commentID) != nil
    }

    @MainActor
    public func showsRootSeparator(afterCommentID commentID: Int) -> Bool {
        guard let index = visibleIndexByID[commentID] else { return false }

        let nextIndex = visibleComments.index(after: index)
        guard nextIndex < visibleComments.endIndex else { return false }

        return visibleComments[nextIndex].level == 0
    }

    @MainActor
    public func nextVisibleThreadID(after commentID: Int?) -> Int? {
        guard !visibleComments.isEmpty else { return nil }
        guard let commentID, let index = visibleIndexByID[commentID] else {
            return visibleComments.first(where: { $0.level == 0 })?.id
        }

        let nextIndex = visibleComments.index(after: index)
        guard nextIndex < visibleComments.endIndex else { return nil }
        return visibleComments[nextIndex...].first(where: { $0.level == 0 })?.id
    }

}

private extension CommentsViewModel {
    /// A comments fetch can race a locally-applied post vote: the fetched
    /// snapshot may predate Hacker News registering the vote and come back
    /// looking un-voted. When the local post's vote state disagrees with the
    /// fresh snapshot, keep the local intent and anchor the snapshot's score
    /// with the pending ±1 delta. Fresh vote links still win so later
    /// unvote taps use current tokens; once the server confirms the vote,
    /// both sides agree and the snapshot passes through untouched.
    func reconciledPost(_ serverPost: Post) -> Post {
        guard let local = post, local.id == serverPost.id,
              local.upvoted != serverPost.upvoted else {
            return serverPost
        }
        var reconciled = serverPost
        reconciled.upvoted = local.upvoted
        reconciled.score = local.upvoted ? serverPost.score + 1 : max(serverPost.score - 1, 0)
        return reconciled
    }

    struct VisibleCommentSignature: Equatable {
        let id: Int
        let visibility: CommentVisibilityType
    }

    func rebuildCommentIndexes() {
        indexByID = [:]
        parentIndexByID = [:]

        var validCommentIDs = Set<Int>()
        var stack: [(index: Int, level: Int)] = []
        // Normalize visibility in one pass and publish at most one array update.
        var updated = allComments
        var didUpdate = false
        for index in updated.indices {
            let comment = updated[index]
            validCommentIDs.insert(comment.id)
            indexByID[comment.id] = index
            if comment.visibility == .compact {
                collapsedCommentIDs.insert(comment.id)
            } else if comment.visibility == .hidden {
                updated[index] = comment.withVisibility(.visible)
                didUpdate = true
            }

            while let last = stack.last, comment.level <= last.level {
                stack.removeLast()
            }

            if let parent = stack.last {
                parentIndexByID[comment.id] = parent.index
            }

            stack.append((index: index, level: comment.level))
        }

        if didUpdate { allComments = updated }
        collapsedCommentIDs.formIntersection(validCommentIDs)
    }

    func updateVisibleComments() {
        rebuildVisibleComments(forceRevisionBump: false)
    }

    /// Rebuilds `visibleComments` from the full comment list. When `forceRevisionBump` is
    /// false (collapse/expand path), it skips the work when only the collapse signature is
    /// unchanged. When true (voting/content-update path), it always reassigns
    /// `visibleComments` and bumps `visibleRevision` because a comment's content changed
    /// even though its presence/visibility did not.
    func rebuildVisibleComments(forceRevisionBump: Bool) {
        var updatedComments: [Comment] = []
        var hiddenUntilLevel: Int?

        for comment in comments {
            if let hiddenLevel = hiddenUntilLevel {
                guard comment.level <= hiddenLevel else { continue }
                hiddenUntilLevel = nil
            }

            updatedComments.append(comment)

            if collapsedCommentIDs.contains(comment.id) {
                hiddenUntilLevel = comment.level
            }
        }

        let updatedSignature = updatedComments.map { comment in
            VisibleCommentSignature(
                id: comment.id,
                visibility: collapsedCommentIDs.contains(comment.id) ? .compact : .visible
            )
        }

        if !forceRevisionBump, updatedSignature == visibleSignature {
            return
        }
        visibleComments = updatedComments
        visibleIndexByID = Dictionary(uniqueKeysWithValues: updatedComments.enumerated().map { index, comment in
            (comment.id, index)
        })
        visibleSignature = updatedSignature
        visibleRevision += 1
    }

    func visibleRootComment(of comment: Comment) -> Comment? {
        guard let commentIndex = indexByID[comment.id] else { return nil }

        for index in (0 ... commentIndex).reversed()
            where comments[index].level == 0 {
            return comments[index]
        }

        return nil
    }

    func ensureAncestorVisibility(forCommentAt index: Int) {
        // Mutate a local copy and assign once for the same reason as rebuildCommentIndexes.
        var updated = allComments
        var currentCommentID = updated[index].id
        while let parentIndex = parentIndexByID[currentCommentID] {
            let parent = updated[parentIndex]
            collapsedCommentIDs.remove(parent.id)
            updated[parentIndex] = parent.withVisibility(.visible)
            currentCommentID = parent.id
        }
        allComments = updated
    }
}

// MARK: - Comment submission

extension CommentsViewModel {
    // MARK: - Comment submission

    /// Submits a comment for this story. The baseline is the caller's currently
    /// loaded children of the target parent; the repository uses it to resolve
    /// the server-created comment. Does not mutate the local tree.
    @MainActor
    public func submitComment(
        parentID: Int,
        text: String,
        author: String
    ) async throws -> CommentSubmissionOutcome {
        let request = CommentSubmissionRequest(
            storyID: postID,
            parentID: parentID,
            expectedAuthor: author,
            text: text
        )
        return try await commentUseCase.submitComment(
            request,
            baselineChildIDs: currentChildIDs(of: parentID)
        )
    }

    /// Re-resolves an unconfirmed submission attempt without re-submitting.
    @MainActor
    public func reconcileSubmittedComment(
        attempt: CommentSubmissionAttempt
    ) async throws -> SubmittedComment? {
        try await commentUseCase.reconcileComment(attempt)
    }

    /// Inserts a server-confirmed comment into the loaded tree and refreshes
    /// indexes, the visible projection, and the post's comment count. Returns
    /// the inserted comment, an existing comment when the id was already
    /// present (idempotent), or nil when a reply's parent cannot be placed.
    @MainActor
    @discardableResult
    public func insertSubmittedComment(_ submitted: SubmittedComment) -> Comment? {
        if let existingIndex = indexByID[submitted.id] {
            return allComments[existingIndex]
        }

        // A newly submitted HN comment is shown as already upvoted. The
        // confirmation page normally carries the real vote URLs; when it
        // does not, keep that local display state without inventing a token.
        let submittedVoteLinks: VoteLinks? = {
            guard let links = submitted.voteLinks,
                  links.upvote != nil || links.unvote != nil else {
                return nil
            }
            return links
        }()
        let submittedUpvoted = submitted.upvoted || submittedVoteLinks == nil

        var updated = allComments

        if submitted.parentID != postID {
            guard let parentIndex = indexByID[submitted.parentID],
                  allComments.indices.contains(parentIndex) else {
                return nil
            }
            let parent = updated[parentIndex]

            // Insert immediately after the parent so the newest reply appears
            // at the top of that thread, ahead of existing descendants.
            updated.insert(
                Domain.Comment(
                    id: submitted.id,
                    age: "just now",
                    text: submitted.htmlText,
                    by: submitted.author,
                    isFlagged: false,
                    level: parent.level + 1,
                    upvoted: submittedUpvoted,
                    voteLinks: submittedVoteLinks,
                    visibility: .visible
                ),
                at: parentIndex + 1
            )

            // Reveal the parent so the reply is visible; unrelated collapse
            // state is preserved.
            collapsedCommentIDs.remove(parent.id)
            if parent.visibility == .compact {
                updated[parentIndex] = parent.withVisibility(.visible)
            }
        } else {
            // Top-level: appended after the last real comment. The synthetic
            // story-text row is always first, so appending preserves it there.
            updated.append(
                Domain.Comment(
                    id: submitted.id,
                    age: "just now",
                    text: submitted.htmlText,
                    by: submitted.author,
                    isFlagged: false,
                    level: 0,
                    upvoted: submittedUpvoted,
                    voteLinks: submittedVoteLinks,
                    visibility: .visible
                )
            )
        }

        allComments = updated
        rebuildCommentIndexes()
        rebuildVisibleComments(forceRevisionBump: true)
        synchronizePost(afterInserting: true)

        guard let newIndex = indexByID[submitted.id] else { return nil }
        return allComments[newIndex]
    }

    /// Children of the given parent currently loaded in the tree. For the
    /// story itself, the top-level comment ids.
    private func currentChildIDs(of parentID: Int) -> Set<Int> {
        guard let parentIndex = indexByID[parentID] else {
            return Set(allComments.filter { $0.level == 0 }.map(\.id))
        }
        let parentLevel = allComments[parentIndex].level
        var ids = Set<Int>()
        for index in (parentIndex + 1) ..< allComments.endIndex {
            guard allComments[index].level > parentLevel else { break }
            ids.insert(allComments[index].id)
        }
        return ids
    }

    private func synchronizePost(afterInserting inserted: Bool) {
        guard var updatedPost = post else { return }
        updatedPost.comments = allComments.isEmpty ? nil : allComments
        if inserted {
            let realCommentCount = allComments.count(where: { $0.id >= 0 })
            updatedPost.commentsCount = max(
                updatedPost.commentsCount + 1,
                realCommentCount
            )
        }
        post = updatedPost
    }
}
