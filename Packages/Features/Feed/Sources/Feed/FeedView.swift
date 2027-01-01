import DesignSystem
import Domain
import Foundation
import Shared
import SwiftUI
import UIKit

public struct FeedView<Store: NavigationStoreProtocol>: View {
    private let navigationStore: Store
    private let viewModel: FeedViewModel
    private let votingViewModel: VotingViewModel
    private let isSidebar: Bool
    private let whatsNewPanel: WhatsNewPanel?
    private let filterCount: Int
    private let showFilters: () -> Void

    public init(
        navigationStore: Store, viewModel: FeedViewModel, votingViewModel: VotingViewModel,
        isSidebar: Bool, whatsNewPanel: WhatsNewPanel? = nil,
        filterCount: Int, showFilters: @escaping () -> Void
    ) {
        self.navigationStore = navigationStore
        self.viewModel = viewModel
        self.votingViewModel = votingViewModel
        self.isSidebar = isSidebar
        self.whatsNewPanel = whatsNewPanel
        self.filterCount = filterCount
        self.showFilters = showFilters
    }

    public var body: some View {
        Group {
            if viewModel.isLoading, viewModel.posts.isEmpty,
               !viewModel.isAllCaughtUp, !viewModel.isAllFilteredOut {
                AppLoadingStateView(message: "Loading...")
            } else if viewModel.posts.isEmpty, viewModel.error != nil || viewModel.paginationError != nil {
                ContentUnavailableView {
                    Label("Couldn’t Load Stories", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Retry") {
                        Task { await viewModel.refreshFeed() }
                    }
                }
            } else if viewModel.isAllCaughtUp {
                allCaughtUpView
            } else if viewModel.isAllFilteredOut {
                allFilteredOutView
            } else {
                PostList(
                    navigationStore: navigationStore, viewModel: viewModel, votingViewModel: votingViewModel,
                    isSidebar: isSidebar, whatsNewPanel: whatsNewPanel
                )
                .id(viewModel.postType)
                .refreshable { await viewModel.refreshFeed() }
            }
        }
        .task { await viewModel.loadFeed() }
        .navigationTitle(viewModel.postType.displayName)
        .modifier(
            OptionalNavigationSubtitle(
                subtitle: viewModel.postType.subtitle(forBestRange: viewModel.bestRange)
            )
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarTitleMenu {
                if viewModel.postType == .best {
                    BestRangeMenu(viewModel: viewModel)
                    Divider()
                }
                feedOptions([.news, .newest, .best, .active, .pool])
                Divider()
                feedOptions([.ask, .show, .jobs])
                Divider()
                Button(
                    filterCount > 0 ? "Filters (\(filterCount))" : "Filters",
                    systemImage: "line.3.horizontal.decrease",
                    action: showFilters
                )
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.filtersButton)
            }
        }
    }

    private var allCaughtUpView: some View {
        ScrollView {
            ContentUnavailableView {
                Label("All caught up", systemImage: "checkmark.circle")
            } description: {
                Text("You’ve read all the stories loaded so far.")
            } actions: {
                Button("Show Read Posts") {
                    viewModel.showReadPosts()
                }
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.showReadPosts)
            }
            .containerRelativeFrame([.horizontal, .vertical])
        }
        .refreshable { await viewModel.refreshFeed() }
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.allCaughtUp)
    }

    private var allFilteredOutView: some View {
        ScrollView {
            ContentUnavailableView {
                Label("No Stories to Show", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("All loaded stories are hidden by your filters.")
            }
            .containerRelativeFrame([.horizontal, .vertical])
        }
        .refreshable { await viewModel.refreshFeed() }
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.allFilteredOut)
    }

    private func feedOptions(_ types: [Domain.PostType]) -> some View {
        ForEach(types, id: \.self) { type in
            // Menu toggles preserve the group divider and the system's checkmark.
            Toggle(isOn: Binding(get: { viewModel.postType == type }, set: { selected in
                guard selected else { return }
                navigationStore.selectPostType(type)
                Task { await viewModel.changePostType(type) }
            })) {
                Label(type.displayName, systemImage: type.iconName)
            }
            .menuActionDismissBehavior(.enabled)
            .accessibilityIdentifier(AccessibilityIdentifier.Feed.category(type.rawValue))
        }
    }
}

private struct OptionalNavigationSubtitle: ViewModifier {
    let subtitle: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let subtitle {
            content.navigationSubtitle(subtitle)
        } else {
            content
        }
    }
}

private struct BestRangeMenu: View {
    let viewModel: FeedViewModel

    var body: some View {
        Menu("Range", systemImage: "calendar") {
            ForEach(BestRange.pickerOrder, id: \.self) { range in
                Button {
                    Task { await viewModel.changeBestRange(range) }
                } label: {
                    HStack {
                        Text(range.displayName)
                        if range == viewModel.bestRange {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.bestRange(range.rawValue))
            }
        }
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.bestRangeMenu)
        .accessibilityValue(viewModel.bestRange.displayName)
    }
}

public struct SavedPostsView<Store: NavigationStoreProtocol>: View {
    private let navigationStore: Store
    private let viewModel: FeedViewModel
    private let historyViewModel: HistoryViewModel?
    private let votingViewModel: VotingViewModel
    private let isSidebar: Bool

    public init(
        navigationStore: Store, viewModel: FeedViewModel, historyViewModel: HistoryViewModel? = nil,
        votingViewModel: VotingViewModel, isSidebar: Bool
    ) {
        self.navigationStore = navigationStore
        self.viewModel = viewModel
        self.historyViewModel = historyViewModel
        self.votingViewModel = votingViewModel
        self.isSidebar = isSidebar
    }

    public var body: some View {
        // Keep the task alive when an empty list changes to the loading view.
        VStack(spacing: 0) {
            if let historyViewModel {
                historyContent(historyViewModel)
            } else {
                bookmarksContent
            }
        }
        .task(id: historyViewModel != nil) {
            if let historyViewModel {
                await historyViewModel.loadHistory()
            } else {
                await viewModel.loadFeed()
            }
        }
        .navigationTitle(historyViewModel == nil ? "Bookmarks" : "History")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var bookmarksContent: some View {
        if viewModel.posts.isEmpty && !viewModel.isLoading {
            AppEmptyStateView(
                iconSystemName: "bookmark", title: "No bookmarks yet",
                subtitle: "Save stories to keep them here."
            )
        } else {
            PostList(
                navigationStore: navigationStore, viewModel: viewModel, votingViewModel: votingViewModel,
                isSidebar: isSidebar
            )
            .refreshable { await viewModel.refreshFeed() }
        }
    }

    @ViewBuilder
    private func historyContent(_ historyViewModel: HistoryViewModel) -> some View {
        if historyViewModel.isLoading && historyViewModel.items.isEmpty {
            AppLoadingStateView(message: "Loading...")
        } else if historyViewModel.items.isEmpty {
            AppEmptyStateView(
                iconSystemName: "clock.arrow.circlepath", title: "No history yet",
                subtitle: "Stories you open will appear here."
            )
        } else {
            PostList(
                navigationStore: navigationStore, viewModel: viewModel, votingViewModel: votingViewModel,
                isSidebar: isSidebar, historyViewModel: historyViewModel
            )
            .refreshable { await historyViewModel.loadHistory() }
        }
    }
}

public struct SearchView<Store: NavigationStoreProtocol>: View {
    private let navigationStore: Store
    private let viewModel: FeedViewModel
    private let votingViewModel: VotingViewModel
    private let isSidebar: Bool
    @FocusState private var searchFocused: Bool

    public init(navigationStore: Store, viewModel: FeedViewModel, votingViewModel: VotingViewModel, isSidebar: Bool) {
        self.navigationStore = navigationStore
        self.viewModel = viewModel
        self.votingViewModel = votingViewModel
        self.isSidebar = isSidebar
    }

    public var body: some View {
        VStack(spacing: 0) {
            SearchFilters(viewModel: viewModel)
            Divider()
            if viewModel.hasActiveSearch {
                searchResultsContent
            } else {
                ContentUnavailableView("Search Hacker News", systemImage: "magnifyingglass")
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: Binding(get: { viewModel.searchQuery }, set: viewModel.updateSearchQuery),
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Hacker News"
        )
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { searchFocused = false }
        .onChange(of: navigationStore.selectedPostId) { _, _ in searchFocused = false }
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
                subtitle: viewModel.searchAuthor == nil ? "Try a different query." : "Usernames are case sensitive."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            PostList(
                navigationStore: navigationStore, viewModel: viewModel, votingViewModel: votingViewModel,
                isSidebar: isSidebar, isSearch: true
            )
        }
    }
}
