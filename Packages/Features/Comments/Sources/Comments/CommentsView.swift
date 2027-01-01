//
//  CommentsView.swift
//  Comments
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import DesignSystem
import Domain
import Foundation
import Shared
import SwiftUI

public enum CommentsPresentationState: Equatable, Sendable {
    case standard
    case customBrowser(topContentInset: CGFloat)

    var commentScrollTopInset: CGFloat {
        switch self {
        case .standard:
            0
        case let .customBrowser(topContentInset):
            max(topContentInset, 0)
        }
    }

    var isEmbeddedBrowser: Bool {
        switch self {
        case .standard:
            false
        case .customBrowser:
            true
        }
    }
}

public struct CommentsView<Store: NavigationStoreProtocol>: View {
    private let navigationStore: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.appRuntimePolicy) private var appRuntimePolicy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SessionService.self) private var sessionService
    private let showsPostHeader: Bool
    private let allowsRefresh: Bool
    private let showsToolbar: Bool
    private let controlsNavigationBarVisibility: Bool
    private let presentationState: CommentsPresentationState
    private let postHeaderMatchedGeometryNamespace: Namespace.ID?
    private let isPostHeaderMatchedGeometrySource: Bool
    private let titleVisible: Binding<Bool>?
    private let toolbarGeometry: CommentsToolbarGeometry?
    private let isInteractionEnabled: Bool
    private let recordsResolvedLinkVisit: Bool
    private let onPostLinkTap: (() -> Void)?
    private let onTitleDragChanged: ((DragGesture.Value) -> Void)?
    private let onTitleDragEnded: ((DragGesture.Value) -> Void)?
    private let onPostHeaderDragChanged: ((DragGesture.Value) -> Void)?
    private let onPostHeaderDragEnded: ((DragGesture.Value) -> Void)?
    @State private var viewModel: CommentsViewModel
    @State private var votingViewModel: VotingViewModel
    @State private var titleVisibility: CommentsHeaderTitleVisibility
    private let highlightedCommentID: Int?
    @State private var pendingCommentID: Int?
    @State private var replyScrollTarget: Int?
    @State private var composer: CommentComposerModel
}

public extension CommentsView {
    init(
        navigationStore: Store,
        postID: Int,
        initialPost: Post? = nil,
        targetCommentID: Int? = nil,
        showsPostHeader: Bool = true,
        allowsRefresh: Bool = true,
        showsToolbar: Bool = true,
        controlsNavigationBarVisibility: Bool = true,
        presentationState: CommentsPresentationState = .standard,
        postHeaderMatchedGeometryNamespace: Namespace.ID? = nil,
        isPostHeaderMatchedGeometrySource: Bool = true,
        headerTitleVisibility: CommentsHeaderTitleVisibility? = nil,
        toolbarGeometry: CommentsToolbarGeometry? = nil,
        titleVisible: Binding<Bool>? = nil,
        isInteractionEnabled: Bool = true,
        recordsResolvedLinkVisit: Bool = false,
        onPostLinkTap: (() -> Void)? = nil,
        onTitleDragChanged: ((DragGesture.Value) -> Void)? = nil,
        onTitleDragEnded: ((DragGesture.Value) -> Void)? = nil,
        onPostHeaderDragChanged: ((DragGesture.Value) -> Void)? = nil,
        onPostHeaderDragEnded: ((DragGesture.Value) -> Void)? = nil,
        viewModel: CommentsViewModel? = nil,
        votingViewModel: VotingViewModel? = nil
    ) {
        self.navigationStore = navigationStore
        self.showsPostHeader = showsPostHeader
        self.allowsRefresh = allowsRefresh
        self.showsToolbar = showsToolbar
        self.controlsNavigationBarVisibility = controlsNavigationBarVisibility
        self.presentationState = presentationState
        self.postHeaderMatchedGeometryNamespace = postHeaderMatchedGeometryNamespace
        self.isPostHeaderMatchedGeometrySource = isPostHeaderMatchedGeometrySource
        self.titleVisible = titleVisible
        self.toolbarGeometry = toolbarGeometry
        self.isInteractionEnabled = isInteractionEnabled
        self.recordsResolvedLinkVisit = recordsResolvedLinkVisit
        self.onPostLinkTap = onPostLinkTap
        self.onTitleDragChanged = onTitleDragChanged
        self.onTitleDragEnded = onTitleDragEnded
        self.onPostHeaderDragChanged = onPostHeaderDragChanged
        self.onPostHeaderDragEnded = onPostHeaderDragEnded
        _titleVisibility = State(initialValue: headerTitleVisibility ?? CommentsHeaderTitleVisibility())
        let initialTargetID = targetCommentID ?? (initialPost == nil && viewModel == nil ? postID : nil)
        highlightedCommentID = targetCommentID
        // A fold can reconstruct the detail after the reader has scrolled past the reply.
        let restoring = navigationStore.commentScrollAnchor(for: postID) != nil
        _pendingCommentID = State(initialValue: restoring ? nil : initialTargetID)
        let resolvedViewModel = viewModel ?? CommentsViewModel(postID: postID, initialPost: initialPost)
        _viewModel = State(initialValue: resolvedViewModel)
        _composer = State(initialValue: resolvedViewModel.composer)
        if let votingViewModel {
            _votingViewModel = State(initialValue: votingViewModel)
        } else {
            let container = DependencyContainer.shared
            _votingViewModel = State(initialValue: VotingViewModel(
                votingStateProvider: container.getVotingStateProvider(),
                commentVotingStateProvider: container.getCommentVotingStateProvider(),
                authenticationUseCase: container.getAuthenticationUseCase()
            ))
        }
    }

    init(
        navigationStore: Store,
        post: Post,
        targetCommentID: Int? = nil,
        showsPostHeader: Bool = true,
        allowsRefresh: Bool = true,
        showsToolbar: Bool = true,
        controlsNavigationBarVisibility: Bool = true,
        presentationState: CommentsPresentationState = .standard,
        postHeaderMatchedGeometryNamespace: Namespace.ID? = nil,
        isPostHeaderMatchedGeometrySource: Bool = true,
        headerTitleVisibility: CommentsHeaderTitleVisibility? = nil,
        toolbarGeometry: CommentsToolbarGeometry? = nil,
        titleVisible: Binding<Bool>? = nil,
        isInteractionEnabled: Bool = true,
        onPostLinkTap: (() -> Void)? = nil,
        onTitleDragChanged: ((DragGesture.Value) -> Void)? = nil,
        onTitleDragEnded: ((DragGesture.Value) -> Void)? = nil,
        onPostHeaderDragChanged: ((DragGesture.Value) -> Void)? = nil,
        onPostHeaderDragEnded: ((DragGesture.Value) -> Void)? = nil,
        viewModel: CommentsViewModel? = nil,
        votingViewModel: VotingViewModel? = nil
    ) {
        self.init(
            navigationStore: navigationStore,
            postID: post.id,
            initialPost: post,
            targetCommentID: targetCommentID,
            showsPostHeader: showsPostHeader,
            allowsRefresh: allowsRefresh,
            showsToolbar: showsToolbar,
            controlsNavigationBarVisibility: controlsNavigationBarVisibility,
            presentationState: presentationState,
            postHeaderMatchedGeometryNamespace: postHeaderMatchedGeometryNamespace,
            isPostHeaderMatchedGeometrySource: isPostHeaderMatchedGeometrySource,
            headerTitleVisibility: headerTitleVisibility,
            toolbarGeometry: toolbarGeometry,
            titleVisible: titleVisible,
            isInteractionEnabled: isInteractionEnabled,
            onPostLinkTap: onPostLinkTap,
            onTitleDragChanged: onTitleDragChanged,
            onTitleDragEnded: onTitleDragEnded,
            onPostHeaderDragChanged: onPostHeaderDragChanged,
            onPostHeaderDragEnded: onPostHeaderDragEnded,
            viewModel: viewModel,
            votingViewModel: votingViewModel
        )
    }
}

private extension CommentsView {
    private var canComment: Bool {
        appRuntimePolicy.allowsCommenting
            && sessionService.authenticationState == .authenticated
    }
}

public extension CommentsView {
    var body: some View {
        Group {
            if viewModel.post != nil {
                CommentsContentView(
                    showsPostHeader: showsPostHeader,
                    handleLinkTap: handleLinkTap,
                    toggleCommentVisibility: toggleCommentVisibility,
                    updateTitleVisibility: { titleVisible?.wrappedValue = $0 },
                    presentationState: presentationState,
                    postHeaderMatchedGeometryNamespace: postHeaderMatchedGeometryNamespace,
                    isPostHeaderMatchedGeometrySource: isPostHeaderMatchedGeometrySource,
                    titleVisibility: titleVisibility,
                    onPostHeaderDragChanged: onPostHeaderDragChanged,
                    onPostHeaderDragEnded: onPostHeaderDragEnded,
                    viewModel: viewModel,
                    votingViewModel: votingViewModel,
                    pendingCommentID: $pendingCommentID,
                    highlightedCommentID: highlightedCommentID,
                    canComment: canComment,
                    composer: composer,
                    replyScrollTarget: $replyScrollTarget,
                    onReply: handleReplyActivation(commentID:author:),
                    onSubmitComposerDraft: {
                        Task { await submitComposerDraft() }
                    },
                    restoredCommentID: {
                        navigationStore.commentScrollAnchor(for: viewModel.postID)
                    },
                    onTopCommentChange: { commentID in
                        navigationStore.setCommentScrollAnchor(commentID, for: viewModel.postID)
                    }
                )
            } else if !viewModel.isPostLoading {
                CommentsLoadErrorView()
            } else {
                AppLoadingStateView(message: "Loading...")
            }
        }
        .tint(AppColors.appTintColor)
        // Keep the modifier structure stable while the persistent detail changes bars.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(navigationBarVisibility, for: .navigationBar)
        .toolbar {
            if showsToolbar {
                ToolbarItem(placement: .principal) {
                    if let post = viewModel.post {
                        ToolbarTitle(
                            post: post,
                            showThumbnails: viewModel.showThumbnails,
                            titleVisibility: titleVisibility,
                            accessibilityIdentifier: presentationState.isEmbeddedBrowser
                                ? AccessibilityIdentifier.Browser.expandedCommentsTitle
                                : nil,
                            isAlwaysHittable: presentationState.isEmbeddedBrowser,
                            barTitleSuppression: presentationState.isEmbeddedBrowser ? toolbarGeometry : nil,
                            onTap: handleLinkTap,
                            onDragChanged: onTitleDragChanged,
                            onDragEnded: onTitleDragEnded,
                        )
                    }
                }
                commentsActionsToolbarItems
            }
        }
        .task { [navigationStore] in
            votingViewModel.navigationStore = navigationStore
            viewModel.onPostUpdated = { [weak navigationStore, postID = viewModel.postID] updatedPost in
                guard let navigationStore, navigationStore.selectedPostId == postID, let updatedPost else { return }
                navigationStore.selectedPost = updatedPost
            }
            await viewModel.loadComments(ensuringCommentID: pendingCommentID)
            guard !Task.isCancelled else { return }
            if recordsResolvedLinkVisit {
                await viewModel.recordResolvedLinkVisit()
            }
            if let targetID = pendingCommentID {
                _ = viewModel.revealComment(withId: targetID)
            }
        }
        .if(allowsRefresh) { view in
            view.refreshable {
                await viewModel.refreshComments()
                guard !Task.isCancelled else { return }
                if let targetID = pendingCommentID {
                    _ = viewModel.revealComment(withId: targetID)
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            if handleHackerNewsPostLink(url) {
                return .handled
            }
            if navigationStore.openURLInPrimaryContext(url) {
                return .handled
            }
            LinkOpener.openURL(url, with: viewModel.post)
            return .handled
        })
        .alert(
            "Vote Error",
            isPresented: Binding(
                get: { votingViewModel.lastError != nil },
                set: { newValue in if newValue == false { votingViewModel.clearError() } },
            ),
        ) {
            Button("OK") { votingViewModel.clearError() }
        } message: {
            Text(votingViewModel.lastError?.localizedDescription ?? "Failed to vote. Please try again.")
        }
        .task { @MainActor in
            votingViewModel.navigationStore = navigationStore
        }
        .alert(
            composerAlertTitle,
            isPresented: Binding(
                get: { composer.alert != nil },
                set: { if !$0 { composer.alert = nil } }
            ),
            presenting: composer.alert
        ) { alert in
            composerAlertActions(for: alert)
        } message: { alert in
            Text(composerAlertMessage(for: alert))
        }
        .onChange(of: canComment) { _, available in
            guard !available else { return }
            withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
                composer.collapsePreservingDraft()
            }
        }
        .onChange(of: isInteractionEnabled) { _, enabled in
            guard !enabled else { return }
            withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
                composer.collapsePreservingDraft()
            }
        }
    }
}

private extension CommentsView {
    var navigationBarVisibility: Visibility {
        guard controlsNavigationBarVisibility else { return .automatic }
        return showsToolbar ? .visible : .hidden
    }

    @ToolbarContentBuilder
    var commentsActionsToolbarItems: some ToolbarContent {
        if #available(iOS 27.1, *) {
            AdaptiveCommentsToolbarActions(post: viewModel.post)
        } else {
            ToolbarItem(placement: .navigationBarTrailing) {
                if let post = viewModel.post {
                    ShareMenu(post: post, toolbarGeometry: toolbarGeometry)
                }
            }
        }
    }

    private func handleLinkTap() {
        // Self posts have no external link; their URL is the HN item page of
        // this very view, so opening it would just re-push these comments.
        guard let post = viewModel.post,
              !HackerNewsConstants.isItemURL(post.url)
        else { return }
        if let onPostLinkTap {
            onPostLinkTap()
            return
        }
        if navigationStore.openURLInPrimaryContext(post.url) {
            return
        }
        LinkOpener.openURL(post.url, with: post)
    }

    private func handleHackerNewsPostLink(_ url: URL) -> Bool {
        guard let itemId = CommentsLinkNavigator.hackerNewsItemID(from: url) else { return false }

        if viewModel.revealComment(withId: itemId) {
            pendingCommentID = itemId
            return true
        }

        if let currentPostId = viewModel.post?.id, currentPostId == itemId {
            return true
        }

        // Push the linked item over these comments so Back returns here.
        if !navigationStore.openURLInPrimaryContext(url) {
            navigationStore.showPost(withId: itemId)
        }
        return true
    }

    private func toggleCommentVisibility(withID commentID: Int) -> Comment? {
        viewModel.toggleCommentVisibility(withID: commentID)
    }

}

enum CommentsLinkNavigator {
    static func hackerNewsItemID(from url: URL) -> Int? {
        HackerNewsConstants.itemID(from: url)
    }
}

// MARK: - Comment submission

extension CommentsView {
    // MARK: - Comment submission

    private func submitComposerDraft() async {
        // Central gate: never issue comment-form network traffic while the
        // feature or session is unavailable.
        guard composer.isPosting else { return }
        guard canComment else {
            composer.postingFailed(message: "Comments are currently unavailable.")
            return
        }
        guard let author = sessionService.username else {
            await handleSessionExpiry()
            return
        }

        let parentID: Int
        switch composer.target {
        case .story:
            parentID = viewModel.postID
        case let .reply(commentID, _):
            parentID = commentID
        }

        do {
            let outcome = try await viewModel.submitComment(
                parentID: parentID,
                text: composer.text,
                author: author
            )
            handleSubmissionOutcome(outcome)
        } catch let error as CommentSubmissionError {
            await handleSubmissionError(error)
        } catch {
            composer.postingFailed(
                message: "Couldn’t post this comment. Your draft has been kept."
            )
        }
    }

    private func handleSubmissionOutcome(_ outcome: CommentSubmissionOutcome) {
        switch outcome {
        case let .confirmed(submitted):
            if let inserted = viewModel.insertSubmittedComment(submitted) {
                pendingCommentID = inserted.id
            }
            withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
                composer.postingSucceeded()
            }
        case let .unconfirmed(attempt):
            composer.postingBecameUnconfirmed(attempt: attempt)
        }
    }

    private func handleSubmissionError(_ error: CommentSubmissionError) async {
        switch error {
        case .unauthenticated:
            await handleSessionExpiry()
        case .commentingUnavailable:
            composer.postingFailed(message: "Hacker News is not accepting replies to this item.")
        case let .rejected(message):
            composer.postingFailed(message: message ?? "Couldn’t post this comment. Your draft has been kept.")
        case .empty, .invalidTarget, .malformedResponse:
            composer.postingFailed(message: "Couldn’t post this comment. Your draft has been kept.")
        }
    }

    private func reconcileUnconfirmedComment() async {
        guard case let .outcomeUnknown(attempt) = composer.submissionState else { return }
        do {
            if let submitted = try await viewModel.reconcileSubmittedComment(attempt: attempt) {
                if let inserted = viewModel.insertSubmittedComment(submitted) {
                    pendingCommentID = inserted.id
                }
                withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
                    composer.outcomeUnknownResolved()
                }
            } else {
                composer.outcomeUnknownStillUnresolved()
            }
        } catch {
            composer.outcomeUnknownStillUnresolved()
        }
    }

    private func handleSessionExpiry() async {
        // Draft and target stay in the composer; the gate hides all commenting
        // UI while logged out. If the same comments view survives a re-login,
        // the preserved collapsed draft reappears.
        withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
            composer.sessionDidExpire()
        }
        let container = DependencyContainer.shared
        try? await container.getAuthenticationUseCase().logout()
        NotificationCenter.default.post(name: .userDidLogout, object: nil)
        navigationStore.showLogin()
    }

    // MARK: - Reply activation

    private func handleReplyActivation(commentID: Int, author: String) {
        guard canComment, !composer.isPosting else { return }
        withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
            composer.activateReply(commentID: commentID, author: author)
        }
        presentReplyTarget(commentID: commentID)
    }

    private func presentReplyTarget(commentID: Int) {
        _ = viewModel.revealComment(withId: commentID)
        replyScrollTarget = commentID
        withAnimation(ComposerMotion.animation(isReducedMotion: reduceMotion)) {
            composer.expand()
        }
    }

    // MARK: - Composer alerts

    private var composerAlertTitle: String {
        switch composer.alert {
        case .outcomeUnknown: "Couldn’t confirm this comment"
        case nil: ""
        }
    }

    @ViewBuilder
    private func composerAlertActions(for alert: CommentComposerAlert) -> some View {
        switch alert {
        case .outcomeUnknown:
            Button("Check Again") {
                Task { await reconcileUnconfirmedComment() }
            }
            Button("Keep Draft") { composer.alert = nil }
        }
    }

    private func composerAlertMessage(for alert: CommentComposerAlert) -> String {
        switch alert {
        case .outcomeUnknown:
            "Hackers could not confirm whether Hacker News accepted this comment. "
                + "Check the thread before posting it again."
        }
    }
}
