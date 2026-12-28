import DesignSystem
import Domain
import Foundation
import Shared
import SwiftUI
import UIKit

/// All three lists share row actions and appearance. Keep each list's identity
/// stable when the phone folds and its primary column changes width.
struct PostList<Store: NavigationStoreProtocol>: View {
    @Environment(SessionService.self) private var session
    @Environment(ToastPresenter.self) private var toast
    let navigationStore: Store
    let viewModel: FeedViewModel
    let votingViewModel: VotingViewModel
    let isSidebar: Bool
    var isSearch = false
    var whatsNewPanel: WhatsNewPanel?

    var body: some View {
        List {
            if let whatsNewPanel {
                WhatsNewPanelRow(panel: whatsNewPanel)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(isSearch ? viewModel.searchResults : viewModel.posts, id: \.id) {
                postRow(for: $0)
            }
            if isSearch { searchPaginationFooter }
        }
        .listStyle(.plain)
        .scrollContentBackground(isSidebar ? .hidden : .automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(
            isSearch ? AccessibilityIdentifier.Feed.searchResults : AccessibilityIdentifier.Feed.list
        )
        .onChange(of: navigationStore.selectedPost) { _, newPost in
            if let updatedPost = newPost {
                viewModel.replacePost(updatedPost)
            }
        }
        .alert(
            "Vote Error",
            isPresented: Binding(
                get: { votingViewModel.lastError != nil },
                set: { newValue in
                    if newValue == false { votingViewModel.clearError() }
                },
            ),
        ) {
            Button("OK") { votingViewModel.clearError() }
        } message: {
            Text(votingViewModel.lastError?.localizedDescription ?? "Failed to vote. Please try again.")
        }
        .alert(
            "Couldn’t Load More Stories",
            isPresented: Binding(
                get: { !isSearch && viewModel.paginationError != nil },
                set: { if !$0 { viewModel.clearPaginationError() } }
            )
        ) {
            Button("Retry") {
                Task { await viewModel.loadNextPage() }
            }
            Button("Cancel", role: .cancel) {
                viewModel.clearPaginationError()
            }
        } message: {
            Text("Check your connection and try again.")
        }
    }

    private func postRow(for post: Domain.Post) -> some View {
        PostRowView(
            post: post,
            votingViewModel: votingViewModel,
            resolvesVoteOnTap: resolvesVoteOnTap(for: post),
            showThumbnails: viewModel.showThumbnails,
            compactMode: viewModel.compactFeedDesign,
            dimReadPost: viewModel.dimReadPosts,
            opensArticle: viewModel.opensArticle(for: post),
            onRowTap: {
                if viewModel.opensArticle(for: post) {
                    handleLinkTap(post: post)
                } else {
                    handleCommentsTap(post: post)
                }
            },
            onLinkTap: { handleLinkTap(post: post) },
            onCommentsTap: { handleCommentsTap(post: post) },
            onUpvoteTap: { await upvote(post) },
            onUnvoteTap: { await unvote(post) },
            onBookmarkToggle: {
                await viewModel.toggleBookmark(for: post)
            }
        )
        // Same row structure in both presentations, so rows keep their identity when the
        // width changes; only values differ.
        .listRowBackground(sidebarRowBackground(isSelected: isSidebar && navigationStore.selectedPostId == post.id))
        .onAppear {
            if !isSearch, post.id == viewModel.posts.last?.id {
                Task {
                    await viewModel.loadNextPage()
                }
            }
            if isSearch, post.id == viewModel.searchResults.last?.id {
                Task {
                    await viewModel.loadNextSearchPage()
                }
            }
        }
        .if(shouldShowVoteActions(for: post)) { view in
            view.swipeActions(edge: .leading, allowsFullSwipe: true) {
                voteSwipeAction(for: post)
            }
        }
        .listRowSeparator(.hidden, edges: .top)
        .listRowSeparator(.visible, edges: .bottom)
        .contextMenu { contextMenuContent(for: post) }
        .menuOrder(.fixed)
        .accessibilityValue(post.isRead ? (viewModel.dimReadPosts ? "read, dimmed" : "read") : "unread")
    }

    @ViewBuilder
    private func sidebarRowBackground(isSelected: Bool) -> some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.tertiarySystemFill))
                .padding(.horizontal, 8)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func voteSwipeAction(for post: Domain.Post) -> some View {
        if post.upvoted && (post.voteLinks?.unvote != nil || resolvesVoteOnTap(for: post)) {
            Button {
                Task { _ = await unvote(post) }
            } label: {
                Image(systemName: "arrow.uturn.down")
            }
            .tint(.orange)
            .accessibilityLabel("Unvote")
        } else {
            Button {
                Task { _ = await upvote(post) }
            } label: {
                Image(systemName: "arrow.up")
            }
            .tint(AppColors.upvotedColor)
            .accessibilityLabel("Upvote")
        }
    }

    @ViewBuilder
    private func contextMenuContent(for post: Domain.Post) -> some View {
        if post.voteLinks == nil, resolvesVoteOnTap(for: post) {
            if post.upvoted {
                Button {
                    Task { _ = await unvote(post) }
                } label: {
                    Label("Unvote", systemImage: "arrow.uturn.down")
                }
            } else {
                Button {
                    Task { _ = await upvote(post) }
                } label: {
                    Label("Upvote", systemImage: "arrow.up")
                }
            }
        } else {
            VotingContextMenuItems.postVotingMenuItems(
                for: post,
                onVote: {
                    Task { _ = await upvote(post) }
                },
                onUnvote: {
                    Task { _ = await unvote(post) }
                }
            )
        }

        Divider()

        if !HackerNewsConstants.isItemURL(post.url) {
            Button { handleLinkTap(post: post) } label: {
                Label("Open Link", systemImage: "safari")
            }
        }

        Button {
            Task {
                _ = await viewModel.toggleBookmark(for: post)
            }
        } label: {
            Label(
                post.isBookmarked ? "Remove Bookmark" : "Save Bookmark",
                systemImage: post.isBookmarked ? "bookmark.slash" : "bookmark"
            )
        }

        Button { ContentSharePresenter.shared.sharePost(post) } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        ProfileButton(post.by, fromFeed: true)
    }

    @ViewBuilder
    private var searchPaginationFooter: some View {
        if viewModel.isLoadingMoreSearchResults {
            HStack {
                Spacer()
                ProgressView()
                    .tint(nil)
                Spacer()
            }
            .listRowSeparator(.hidden)
        } else if let error = viewModel.searchError, !viewModel.searchResults.isEmpty {
            Text(error.localizedDescription)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowSeparator(.hidden)
        }
    }

    private func handleCommentsTap(post: Domain.Post) {
        viewModel.openPost(post, presentation: .expandedComments, in: navigationStore, isSidebar: isSidebar)
    }

    private func handleLinkTap(post: Domain.Post) {
        viewModel.openPost(post, presentation: .collapsedBrowser, in: navigationStore, isSidebar: isSidebar)
    }
}

private extension PostList {
    func shouldShowVoteActions(for post: Domain.Post) -> Bool {
        if post.upvoted {
            return post.voteLinks?.unvote != nil || resolvesVoteOnTap(for: post)
        }
        return post.voteLinks?.upvote != nil || resolvesVoteOnTap(for: post)
    }

    func resolvesVoteOnTap(for post: Domain.Post) -> Bool {
        post.voteLinks == nil && session.username != post.by
    }

    @MainActor
    func upvote(_ post: Domain.Post) async -> Bool {
        guard !post.upvoted else { return false }
        var postToVote = post
        if postToVote.voteLinks == nil {
            guard session.authenticationState == .authenticated else {
                navigationStore.showLogin()
                return false
            }
            do {
                postToVote = try await viewModel.resolveVote(for: post)
                guard postToVote.by == post.by else { return false }
            } catch {
                toast.show(text: "Couldn’t load voting details. Try again.", kind: .failure)
                return false
            }
            if postToVote.upvoted {
                viewModel.replacePost(postToVote)
                return true
            }
        }
        guard votingViewModel.canVote(item: postToVote) else {
            toast.show(text: "Voting is unavailable for this post.")
            return false
        }
        await votingViewModel.upvote(post: &postToVote)
        guard postToVote.upvoted else { return false }
        viewModel.replacePost(postToVote)
        return true
    }

    @MainActor
    func unvote(_ post: Domain.Post) async -> Bool {
        guard post.upvoted else { return false }
        var postToUnvote = post
        if postToUnvote.voteLinks == nil {
            guard session.authenticationState == .authenticated else {
                navigationStore.showLogin()
                return false
            }
            do {
                postToUnvote = try await viewModel.resolveVote(for: post)
                guard postToUnvote.by == post.by else { return false }
            } catch {
                toast.show(text: "Couldn’t load voting details. Try again.", kind: .failure)
                return false
            }
            if !postToUnvote.upvoted {
                viewModel.replacePost(postToUnvote)
                return true
            }
        }
        guard votingViewModel.canUnvote(item: postToUnvote) else {
            toast.show(text: "Voting is unavailable for this post.")
            return false
        }
        await votingViewModel.unvote(post: &postToUnvote)
        guard !postToUnvote.upvoted else { return false }
        if let existingLinks = postToUnvote.voteLinks {
            postToUnvote.voteLinks = VoteLinks(upvote: existingLinks.upvote, unvote: nil)
        }
        viewModel.replacePost(postToUnvote)
        return true
    }
}
