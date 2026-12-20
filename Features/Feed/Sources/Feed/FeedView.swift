import DesignSystem
import Domain
import Foundation
import Shared
import SwiftUI
import UIKit

public struct FeedView<Store: NavigationStoreProtocol>: View {
    @Environment(SessionService.self) private var session
    @Environment(\.profileNavigation) private var profileNavigation
    private let navigationStore: Store
    let isSidebar: Bool
    let whatsNewPanel: WhatsNewPanel?
    @State private var viewModel: FeedViewModel
    @State private var votingViewModel: VotingViewModel
    @State private var selectedPostType: Domain.PostType
    @State private var selectedPostId: Int?
    @State private var searchText: String

    public init(
        navigationStore: Store,
        viewModel: FeedViewModel = FeedViewModel(),
        votingViewModel: VotingViewModel? = nil,
        isSidebar: Bool = false,
        whatsNewPanel: WhatsNewPanel? = nil
    ) {
        self.navigationStore = navigationStore
        _viewModel = State(initialValue: viewModel)
        _selectedPostType = State(initialValue: viewModel.postType)
        let container = DependencyContainer.shared
        let defaultVotingViewModel = VotingViewModel(
            votingStateProvider: container.getVotingStateProvider(),
            commentVotingStateProvider: container.getCommentVotingStateProvider(),
            authenticationUseCase: container.getAuthenticationUseCase()
        )
        _votingViewModel = State(initialValue: votingViewModel ?? defaultVotingViewModel)
        _searchText = State(initialValue: viewModel.searchQuery)
        self.isSidebar = isSidebar
        self.whatsNewPanel = whatsNewPanel
    }

    public var body: some View {
        contentView
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The same system title menu in every layout, so folding doesn't swap
                // the category control for a different kind of item.
                if !viewModel.hasActiveSearch {
                    ToolbarTitleMenu {
                        postTypeTitleMenu
                    }
                }
                if session.authenticationState == .authenticated, let username = session.username {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("My Profile", systemImage: "person.crop.circle") {
                            profileNavigation?.showProfile(username, fromFeed: true)
                        }
                    }
                }
                if #available(iOS 27.1, *), isSidebar, UIDevice.current.userInterfaceIdiom == .phone {
                    DefaultToolbarItem(kind: .search, placement: .topBarTrailing)
                        .axisBehavior(.horizontalOnly)
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                        .axisBehavior(.horizontalOnly)
                    settingsToolbarItem
                } else {
                    settingsToolbarItem
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
            }
            .searchable(text: $searchText, placement: .toolbar, prompt: "Search Hacker News")
            .searchToolbarBehavior(.minimize)
            .onChange(of: searchText) { _, newValue in
                viewModel.updateSearchQuery(newValue)
            }
            .onChange(of: viewModel.searchQuery) { _, newValue in
                if newValue != searchText {
                    searchText = newValue
                }
            }
            .onChange(of: selectedPostType) { _, newType in
                selectedPostId = nil
                Task { await viewModel.changePostType(newType) }
            }
            .task { @Sendable in
                votingViewModel.navigationStore = navigationStore
                await viewModel.loadFeed()
            }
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
                    get: { viewModel.paginationError != nil },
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
            .onAppear {
                votingViewModel.navigationStore = navigationStore
                if isSidebar {
                    selectedPostId = navigationStore.selectedPostId
                }
            }
            .onChange(of: navigationStore.selectedPostId) { _, postID in
                if isSidebar { selectedPostId = postID }
            }
    }
}

private extension FeedView {
    @ToolbarContentBuilder
    var settingsToolbarItem: some ToolbarContent {
        if #available(iOS 27.1, *) {
            // Moves into the vertical toolbar rail on iPhone Duo; unchanged elsewhere.
            ToolbarItem(id: "feed.settings", placement: .navigationBarTrailing) {
                settingsButton
            }
            .axisBehavior(.verticalPreferred)
        } else {
            ToolbarItem(placement: .navigationBarTrailing) {
                settingsButton
            }
        }
    }

    var navigationTitle: String {
        viewModel.hasActiveSearch ? "Search" : selectedPostType.displayName
    }

    var primaryPostTypes: [Domain.PostType] {
        [.news, .ask, .show, .jobs, .newest, .best, .active]
    }

    var secondaryPostTypes: [Domain.PostType] {
        [.bookmarks]
    }

    var shouldShowBookmarksEmptyState: Bool {
        viewModel.postType == .bookmarks
            && viewModel.posts.isEmpty
            && !viewModel.isLoading
            && !viewModel.hasActiveSearch
    }

    var contentView: some View {
        Group {
            if viewModel.hasActiveSearch {
                searchContentView
            } else if viewModel.isLoading && viewModel.posts.isEmpty && viewModel.postType != .bookmarks {
                AppLoadingStateView(message: "Loading...")
            } else if shouldShowBookmarksEmptyState {
                AppEmptyStateView(
                    iconSystemName: "bookmark",
                    title: "No bookmarks yet",
                    subtitle: "Save stories to keep them here."
                )
            } else {
                feedListView(posts: viewModel.posts, enablePagination: true)
                    .refreshable {
                        await viewModel.refreshFeed()
                    }
            }
        }
        .animation(.default, value: viewModel.hasActiveSearch)
    }

    @ViewBuilder
    private var searchContentView: some View {
        VStack(spacing: 0) {
            searchFilterBar
            Divider()
            searchResultsContent
        }
    }

    @ViewBuilder
    private var searchResultsContent: some View {
        if viewModel.isSearchInProgress && viewModel.searchResults.isEmpty {
            ProgressView("Searching...")
                .tint(nil)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.searchError, viewModel.searchResults.isEmpty {
            AppEmptyStateView(
                iconSystemName: "exclamationmark.triangle",
                title: "Search Failed",
                subtitle: error.localizedDescription
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.searchResults.isEmpty {
            AppEmptyStateView(
                iconSystemName: "magnifyingglass",
                title: "No Results",
                subtitle: "Try a different query."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            feedListView(posts: viewModel.searchResults, enablePagination: false, enableSearchPagination: true)
        }
    }

    private func feedListView(
        posts: [Domain.Post],
        enablePagination: Bool,
        enableSearchPagination: Bool = false
    ) -> some View {
        // Keep one List for both the sidebar and compact presentations. Width changes (such
        // as folding an iPhone Duo) then resize this same scroll view, and the system keeps
        // the reader's place, instead of tearing down one list and building another.
        List {
            feedRows(
                posts: posts,
                enablePagination: enablePagination,
                enableSearchPagination: enableSearchPagination
            )
        }
        .listStyle(.plain)
        .scrollContentBackground(isSidebar ? .hidden : .automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(selectedPostType)
        .accessibilityIdentifier(
            enableSearchPagination ? AccessibilityIdentifier.Feed.searchResults : AccessibilityIdentifier.Feed.list
        )
    }

    @ViewBuilder
    private func feedRows(
        posts: [Domain.Post],
        enablePagination: Bool,
        enableSearchPagination: Bool
    ) -> some View {
        if !enableSearchPagination, let whatsNewPanel {
            WhatsNewPanelRow(panel: whatsNewPanel)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        ForEach(posts, id: \.id) { post in
            postRow(
                for: post,
                enablePagination: enablePagination,
                enableSearchPagination: enableSearchPagination
            )
        }
        if enableSearchPagination {
            searchPaginationFooter
        }
    }

    private func postRow(
        for post: Domain.Post,
        enablePagination: Bool = true,
        enableSearchPagination: Bool = false
    ) -> some View {
        PostRowView(
            post: post,
            votingViewModel: votingViewModel,
            showThumbnails: viewModel.showThumbnails,
            compactMode: viewModel.compactFeedDesign,
            dimReadPost: viewModel.dimReadPosts,
            onLinkTap: { handleLinkTap(post: post) },
            onCommentsTap: { handlePostTap(post: post) },
            onPostUpdated: { updatedPost in
                viewModel.replacePost(updatedPost)
            },
            onBookmarkToggle: {
                await viewModel.toggleBookmark(for: post)
            }
        )
        // Same row structure in both presentations, so rows keep their identity when the
        // width changes; only values differ.
        .listRowBackground(sidebarRowBackground(isSelected: isSidebar && selectedPostId == post.id))
        .onAppear {
            if enablePagination, post == viewModel.posts.last {
                Task {
                    await viewModel.loadNextPage()
                }
            }
            if enableSearchPagination, post == viewModel.searchResults.last {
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
        if post.upvoted && post.voteLinks?.unvote != nil {
            Button {
                Task {
                    var mutablePost = post
                    await votingViewModel.unvote(post: &mutablePost)
                    await MainActor.run {
                        if !mutablePost.upvoted {
                            if let existingLinks = mutablePost.voteLinks {
                                mutablePost.voteLinks = VoteLinks(upvote: existingLinks.upvote, unvote: nil)
                            }
                            viewModel.replacePost(mutablePost)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.uturn.down")
            }
            .tint(.orange)
            .accessibilityLabel("Unvote")
        } else {
            Button {
                Task {
                    var mutablePost = post
                    await votingViewModel.upvote(post: &mutablePost)
                    await MainActor.run {
                        if mutablePost.upvoted {
                            viewModel.replacePost(mutablePost)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up")
            }
            .tint(AppColors.upvotedColor)
            .accessibilityLabel("Upvote")
        }
    }

    @ViewBuilder
    private func contextMenuContent(for post: Domain.Post) -> some View {
        VotingContextMenuItems.postVotingMenuItems(
            for: post,
            onVote: {
                Task { @MainActor in
                    var mutablePost = post
                    await votingViewModel.upvote(post: &mutablePost)
                    await MainActor.run {
                        if mutablePost.upvoted {
                            viewModel.replacePost(mutablePost)
                        }
                    }
                }
            },
            onUnvote: {
                Task { @MainActor in
                    var mutablePost = post
                    await votingViewModel.unvote(post: &mutablePost)
                    await MainActor.run {
                        if !mutablePost.upvoted {
                            if let existingLinks = mutablePost.voteLinks {
                                mutablePost.voteLinks = VoteLinks(upvote: existingLinks.upvote, unvote: nil)
                            }
                            viewModel.replacePost(mutablePost)
                        }
                    }
                }
            }
        )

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
    private var postTypeTitleMenu: some View {
        ForEach(primaryPostTypes, id: \.self) { postType in
            postTypeMenuButton(for: postType)
        }
        if !secondaryPostTypes.isEmpty {
            Divider()
            ForEach(secondaryPostTypes, id: \.self) { postType in
                postTypeMenuButton(for: postType)
            }
        }
    }

    private var settingsButton: some View {
        Button {
            navigationStore.showSettings()
        } label: {
            Label("Settings", systemImage: "gearshape")
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(.primary)
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.settingsButton)
    }

    private var searchSortMenu: some View {
        Menu {
            ForEach(SearchSort.allCases, id: \.self) { sort in
                Button {
                    viewModel.updateSearchSort(sort)
                } label: {
                    HStack {
                        Text(sort.displayName)
                        if sort == viewModel.searchSort {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Label(viewModel.searchSort.displayName, systemImage: "arrow.up.arrow.down")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchSortMenu)
    }

    private var searchDateRangeMenu: some View {
        Menu {
            ForEach(SearchDateRange.allCases, id: \.self) { dateRange in
                Button {
                    viewModel.updateSearchDateRange(dateRange)
                } label: {
                    HStack {
                        Text(dateRange.displayName)
                        if dateRange == viewModel.searchDateRange {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Label(viewModel.searchDateRange.displayName, systemImage: "calendar")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchDateMenu)
    }

    private var searchFilterBar: some View {
        HStack(spacing: 12) {
            searchSortMenu
            searchDateRangeMenu
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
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

    private func postTypeMenuButton(for postType: Domain.PostType) -> some View {
        Button {
            selectedPostType = postType
        } label: {
            HStack {
                Image(systemName: postType.iconName)
                Text(postType.displayName)
                if postType == selectedPostType {
                    Spacer()
                    Image(systemName: "checkmark")
                }
            }
        }
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.category(postType.rawValue))
    }

    private func handlePostTap(post: Domain.Post) {
        viewModel.markPostRead(post)
        let mode = DependencyContainer.shared.getSettingsUseCase().linkBrowserMode
        if mode == .customBrowser, !isSidebar {
            navigationStore.showPostLink(post, presentation: .expandedComments)
            return
        }
        navigationStore.showPost(post)
    }

    private func handleLinkTap(post: Domain.Post) {
        viewModel.markPostRead(post)

        guard !HackerNewsConstants.isItemURL(post.url) else {
            navigationStore.showPost(post)
            return
        }

        let mode = DependencyContainer.shared.getSettingsUseCase().linkBrowserMode
        if mode == .customBrowser {
            selectedPostId = post.id
            navigationStore.showPostLink(post, presentation: .collapsedBrowser)
            return
        }

        if isSidebar {
            navigationStore.showPost(post)
            selectedPostId = post.id
        }
        if navigationStore.openURLInPrimaryContext(post.url, pushOntoDetailStack: false) {
            return
        }
        LinkOpener.openURL(post.url, with: post)
    }

    private func shouldShowVoteActions(for post: Domain.Post) -> Bool {
        (post.voteLinks?.upvote != nil && !post.upvoted)
            || (post.voteLinks?.unvote != nil && post.upvoted)
    }
}

private extension SearchSort {
    var displayName: String {
        switch self {
        case .popular:
            "Popular"
        case .recent:
            "Recent"
        }
    }
}

private extension SearchDateRange {
    var displayName: String {
        switch self {
        case .allTime:
            "All Time"
        case .last24Hours:
            "Last 24 Hours"
        case .pastWeek:
            "Past Week"
        case .pastMonth:
            "Past Month"
        case .pastYear:
            "Past Year"
        }
    }
}
