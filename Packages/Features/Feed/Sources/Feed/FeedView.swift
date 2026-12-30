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

    public init(
        navigationStore: Store, viewModel: FeedViewModel, votingViewModel: VotingViewModel,
        isSidebar: Bool, whatsNewPanel: WhatsNewPanel? = nil
    ) {
        self.navigationStore = navigationStore
        self.viewModel = viewModel
        self.votingViewModel = votingViewModel
        self.isSidebar = isSidebar
        self.whatsNewPanel = whatsNewPanel
    }

    public var body: some View {
        Group {
            if viewModel.isLoading && viewModel.posts.isEmpty {
                AppLoadingStateView(message: "Loading...")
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
                feedOptions([.news, .newest, .best, .active, .pool])
                Divider()
                feedOptions([.ask, .show, .jobs])
            }
            if viewModel.postType == .best {
                ToolbarItem(placement: .topBarTrailing) {
                    BestRangeMenu(viewModel: viewModel)
                }
            }
        }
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

public struct LibraryView<Store: NavigationStoreProtocol>: View {
    private let navigationStore: Store
    private let viewModel: FeedViewModel
    private let votingViewModel: VotingViewModel
    private let isSidebar: Bool

    public init(navigationStore: Store, viewModel: FeedViewModel, votingViewModel: VotingViewModel, isSidebar: Bool) {
        self.navigationStore = navigationStore
        self.viewModel = viewModel
        self.votingViewModel = votingViewModel
        self.isSidebar = isSidebar
    }

    public var body: some View {
        Group {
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
        .task { await viewModel.loadFeed() }
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.inline)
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
