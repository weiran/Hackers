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
    var historyViewModel: HistoryViewModel?

    var body: some View {
        List {
            if let whatsNewPanel {
                WhatsNewPanelRow(panel: whatsNewPanel)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if let historyViewModel {
                ForEach(historyViewModel.sections()) { section in
                    Section {
                        ForEach(section.items) { item in
                            postRow(for: item.post, historyViewModel: historyViewModel)
                        }
                        .onDelete { offsets in
                            let postIDs = offsets.map { section.items[$0].post.id }
                            Task { @MainActor in
                                for postID in postIDs {
                                    await historyViewModel.remove(postID: postID)
                                }
                            }
                        }
                    } header: {
                        Text(section.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color(uiColor: .label))
                            .textCase(nil)
                            .padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            } else {
                ForEach(isSearch ? viewModel.searchResults : viewModel.posts, id: \.id) {
                    postRow(for: $0)
                }
                if isSearch { searchPaginationFooter }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(isSidebar ? .hidden : .automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier(
            isSearch
                ? AccessibilityIdentifier.Feed.searchResults
                : historyViewModel != nil
                    ? AccessibilityIdentifier.Library.historyList
                    : AccessibilityIdentifier.Feed.list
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
                get: { historyViewModel == nil && !isSearch && viewModel.paginationError != nil },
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

    private func postRow(
        for post: Domain.Post,
        historyViewModel: HistoryViewModel? = nil
    ) -> some View {
        let isHistory = historyViewModel != nil
        return row(for: post, historyViewModel: historyViewModel)
            // Same row structure in both presentations, so rows keep their identity when the
            // width changes; only values differ.
            .listRowBackground(sidebarRowBackground(isSelected: isSidebar && navigationStore.selectedPostId == post.id))
            .onAppear { loadMoreIfNeeded(after: post, isHistory: isHistory) }
            .if(!isHistory && shouldShowVoteActions(for: post)) { view in
                view.swipeActions(edge: .leading, allowsFullSwipe: true) {
                    voteSwipeAction(for: post)
                }
            }
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparator(.visible, edges: .bottom)
            .contextMenu { rowContextMenu(for: post, historyViewModel: historyViewModel) }
            .menuOrder(.fixed)
            .accessibilityValue(accessibilityValue(for: post, isHistory: isHistory))
    }
}

private extension PostList {
    private func row(
        for post: Domain.Post,
        historyViewModel: HistoryViewModel?
    ) -> some View {
        let isHistory = historyViewModel != nil
        return PostRowView(
            post: post,
            votingViewModel: votingViewModel,
            resolvesVoteOnTap: resolvesVoteOnTap(for: post),
            showThumbnails: viewModel.showThumbnails,
            compactMode: viewModel.compactFeedDesign,
            dimReadPost: !isHistory && viewModel.dimsReadPosts,
            opensArticle: isHistory ? false : viewModel.opensArticle(for: post),
            onRowTap: {
                if isHistory || !viewModel.opensArticle(for: post) {
                    handleCommentsTap(post: post)
                } else {
                    handleLinkTap(post: post)
                }
            },
            onLinkTap: { handleLinkTap(post: post) },
            onCommentsTap: { handleCommentsTap(post: post) },
            onUpvoteTap: { await upvote(post) },
            onUnvoteTap: { await unvote(post) },
            onBookmarkToggle: { await viewModel.toggleBookmark(for: post) },
            usesLayeredRowButton: isHistory
        )
    }

    private func loadMoreIfNeeded(after post: Domain.Post, isHistory: Bool) {
        guard !isHistory else { return }
        if !isSearch, post.id == viewModel.posts.last?.id {
            Task { await viewModel.loadNextPage() }
        }
        if isSearch, post.id == viewModel.searchResults.last?.id {
            Task { await viewModel.loadNextSearchPage() }
        }
    }

    private func accessibilityValue(for post: Domain.Post, isHistory: Bool) -> String {
        if isHistory { return "read" }
        if !post.isRead { return "unread" }
        return viewModel.dimsReadPosts ? "read, dimmed" : "read"
    }

    @ViewBuilder
    private func rowContextMenu(for post: Domain.Post, historyViewModel: HistoryViewModel?) -> some View {
        contextMenuContent(for: post)
        if let historyViewModel {
            Divider()
            Button(role: .destructive) {
                Task { await historyViewModel.remove(postID: post.id) }
            } label: {
                Label("Remove from History", systemImage: "clock.badge.xmark")
            }
        }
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

        if !isSearch,
           viewModel.postType != .bookmarks,
           let domain = StoryFilters.storyDomain(for: post.url) {
            Divider()

            Button {
                Task {
                    if await viewModel.hideDomain(domain) {
                        toast.show(
                            text: "Hid stories from \(domain)",
                            action: ToastAction(title: "Undo") {
                                Task {
                                    await viewModel.unhideDomain(domain)
                                }
                            }
                        )
                    } else {
                        toast.show(text: "Couldn’t hide stories from \(domain)", kind: .failure)
                    }
                }
            } label: {
                Label("Hide Stories from \(domain)", systemImage: "eye.slash")
            }
        }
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
    func applyVote(_ post: Domain.Post) {
        viewModel.replacePost(post)
        historyViewModel?.replacePost(post)
    }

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
                applyVote(postToVote)
                return true
            }
        }
        guard votingViewModel.canVote(item: postToVote) else {
            toast.show(text: "Voting is unavailable for this post.")
            return false
        }
        await votingViewModel.upvote(post: &postToVote)
        guard postToVote.upvoted else { return false }
        applyVote(postToVote)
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
                applyVote(postToUnvote)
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
        applyVote(postToUnvote)
        return true
    }
}
