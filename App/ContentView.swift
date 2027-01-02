//
//  ContentView.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Authentication
import Comments
import Data
import DesignSystem
import Domain
import Feed
import Foundation
import Settings
import Shared
import SwiftUI
import UIKit

@MainActor
struct MainContentView: View {
    @Environment(ReplyInbox.self) private var inbox
    @State private var profiles = ProfileRepository.appRepository()
    @State private var votingViewModel: VotingViewModel
    @Bindable private var navigationStore: NavigationStore
    @Environment(SessionService.self) private var sessionService
    @Environment(ToastPresenter.self) private var toastPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let whatsNewCoordinator: WhatsNewCoordinator
    @State private var settingsViewModel = SettingsViewModel()
    @State private var feedViewModel = FeedViewModel()
    @State private var bookmarksViewModel = FeedViewModel(bookmarksOnly: true)
    @State private var filtersViewModel: FiltersViewModel
    @State private var historyViewModel: HistoryViewModel
    @State private var detailGeometry = DetailGeometry()
    @State private var visibleDetails: Set<AppDestination> = []
    @State private var readingSplitIDs: [AppDestination: UUID] = [:]
    @State private var showWhatsNewPanel = false

    private var unreadCount: Int {
        guard let username = sessionService.username, inbox.username == username else { return 0 }
        return inbox.unread.count
    }

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var whatsNewPanel: WhatsNewPanel? {
        guard showWhatsNewPanel else { return nil }
        return whatsNewCoordinator.makeWhatsNewPanel(
            onOpen: { navigationStore.showingWhatsNew = true },
            onDismiss: {
                whatsNewCoordinator.markWhatsNewShown()
                withAnimation(.default) {
                    showWhatsNewPanel = false
                }
            }
        )
    }

    init(navigationStore: NavigationStore, container: DependencyContainer = .shared) {
        self.navigationStore = navigationStore
        _votingViewModel = State(initialValue: VotingViewModel(
            votingStateProvider: container.getVotingStateProvider(),
            commentVotingStateProvider: container.getCommentVotingStateProvider(),
            authenticationUseCase: container.getAuthenticationUseCase()
        ))
        _filtersViewModel = State(initialValue: FiltersViewModel(
            storyFiltersController: container.makeStoryFiltersController()
        ))
        _historyViewModel = State(initialValue: HistoryViewModel(
            historyController: container.makeHistoryController(),
            bookmarksController: container.makeBookmarksController()
        ))
        whatsNewCoordinator = WhatsNewCoordinator(
            whatsNewUseCase: container.getWhatsNewUseCase()
        )
    }

    var body: some View {
        @Bindable var current = navigationStore.current
        let isPresentingModal = current.showingLogin || current.showingSettings
            || current.listSheet != nil || navigationStore.showingWhatsNew
        Group {
            if navigationStore.isPad {
                padNavigation
            } else {
                phoneNavigation
            }
        }
        .overlay { safariPresenter }
        .textScaling(for: settingsViewModel.textSize)
        .buttonStyle(AppDefaultButtonStyle())
        .accentColor(.accentColor)
        .onChange(of: isRegularWidth, initial: true) { wasRegular, isRegular in
            DeviceLayout.hasRegularWidthWindow = isRegular
            // UIKit shares the Duo's vertical bar between the split and tab controllers.
            // Replace the split only while reading. Keep the list and inactive tabs
            // mounted when folding the feed, and the pop gesture during link changes.
            guard DeviceLayout.isIPhoneDuo, wasRegular != isRegular,
                  current.preferredCompactColumn == .detail else { return }
            readingSplitIDs[navigationStore.destination] = UUID()
        }
        .onChange(of: navigationStore.destination, initial: true) { _, _ in
            votingViewModel.navigationStore = navigationStore.current
        }
        .onChange(of: sessionService.username) { _, _ in
            if current.listSheet != .filters { current.listSheet = nil }
        }
        .task(id: navigationStore.feed.widgetRequest) {
            guard let request = navigationStore.feed.widgetRequest else { return }
            await openWidgetPost(request)
        }
        .toastOverlay(toastPresenter, isActive: !isPresentingModal)
        .sheet(item: $current.listSheet) { sheet in
            NavigationStack {
                switch sheet {
                case .filters:
                    FiltersView(viewModel: filtersViewModel)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done", systemImage: "checkmark") { current.listSheet = nil }
                            }
                        }
                case .profile, .replies:
                    if let username = sessionService.username, inbox.username == username {
                        ProfileView(
                            username: username, repository: profiles, feed: feedViewModel,
                            voting: votingViewModel, navigation: current,
                            accountTab: sheet == .replies ? .replies : .posts
                        )
                    } else {
                        ProgressView()
                    }
                }
            }
            .textScaling(for: settingsViewModel.textSize)
            .toastOverlay(toastPresenter)
        }
        .sheet(isPresented: $current.showingLogin) {
            LoginView(
                isAuthenticated: sessionService.authenticationState == .authenticated,
                currentUsername: sessionService.username,
                onLogin: { username, password in
                    _ = try await sessionService.authenticate(username: username, password: password)
                },
                onLogout: {
                    try await sessionService.unauthenticate()
                },
                textSize: settingsViewModel.textSize
            )
            .textScaling(for: settingsViewModel.textSize)
            .toastOverlay(toastPresenter)
        }
        .sheet(isPresented: $current.showingSettings) {
            SettingsView(
                viewModel: settingsViewModel,
                filtersViewModel: filtersViewModel,
                isAuthenticated: sessionService.authenticationState == .authenticated,
                currentUsername: sessionService.username,
                onLogin: { username, password in
                    _ = try await sessionService.authenticate(username: username, password: password)
                },
                onLogout: {
                    try await sessionService.unauthenticate()
                },
                onWhatsNewDismiss: {
                    whatsNewCoordinator.markWhatsNewShown()
                }
            )
            .textScaling(for: settingsViewModel.textSize)
            .toastOverlay(toastPresenter)
        }
        .sheet(isPresented: $navigationStore.showingWhatsNew, onDismiss: dismissWhatsNew) {
            whatsNewCoordinator
                .makeWhatsNewView {
                    navigationStore.showingWhatsNew = false
                }
                .textScaling(for: settingsViewModel.textSize)
                .toastOverlay(toastPresenter)
        }
        .task {
            if whatsNewCoordinator.shouldShowWhatsNew() {
                showWhatsNewPanel = true
            }
        }
    }
}

private extension MainContentView {
    // The device chooses the container once. A Duo fold only changes the columns inside each tab.
    private var phoneNavigation: some View {
        TabView(selection: $navigationStore.destination) {
            ForEach(AppDestination.allCases) { place in
                Tab(value: place, role: place == .search ? .search : nil) {
                    phoneSplit(for: place)
                } label: {
                    Label(place.title, systemImage: place.symbol)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func phoneSplit(for place: AppDestination) -> some View {
        @Bindable var reading = navigationStore.navigation(for: place)
        // Switching tabs also dismisses the list. Track the detail stack itself,
        // which stays mounted when a comment link is pushed and popped.
        let hidesTabs = !isRegularWidth && navigationStore.destination == place
            && reading.detailRoot != nil && visibleDetails.contains(place)
        return NavigationSplitView(
            columnVisibility: $reading.columnVisibility,
            preferredCompactColumn: $reading.preferredCompactColumn
        ) {
            primaryColumn(place, reading: reading)
        } detail: {
            detailColumn(reading)
                .onAppear { visibleDetails.insert(place) }
                .onDisappear { visibleDetails.remove(place) }
        }
        .navigationSplitViewStyle(.balanced)
        .id(readingSplitIDs[place])
        .toolbarVisibility(hidesTabs ? .hidden : .automatic, for: .tabBar)
        .environment(\.profileNavigation, reading)
    }

    private var padNavigation: some View {
        @Bindable var reading = navigationStore.current
        return NavigationSplitView(
            columnVisibility: $navigationStore.columnVisibility,
            preferredCompactColumn: $reading.preferredCompactColumn
        ) {
            DestinationSidebar(store: navigationStore)
                .toolbar(removing: .sidebarToggle)
        } content: {
            primaryColumn(navigationStore.destination, reading: reading)
                .navigationBarBackButtonHidden(!isRegularWidth)
                .toolbar(removing: .sidebarToggle)
                .toolbar {
                    if navigationStore.columnVisibility != .all || !isRegularWidth {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Show Sidebar", systemImage: "sidebar.left") {
                                withAnimation {
                                    navigationStore.showSidebar(compact: !isRegularWidth)
                                }
                            }
                        }
                    }
                }
        } detail: {
            detailColumn(reading)
                .id(navigationStore.destination)
                .toolbar(removing: .sidebarToggle)
        }
        .navigationSplitViewStyle(.automatic)
        .onChange(of: navigationStore.columnVisibility, initial: true) { _, _ in
            navigationStore.reconcileSidebar()
        }
        .environment(\.profileNavigation, reading)
    }

    private func primaryColumn(_ place: AppDestination, reading: ReadingNavigation) -> some View {
        Group {
            switch place {
            case .feed:
                FeedView(
                    navigationStore: reading, viewModel: feedViewModel, votingViewModel: votingViewModel,
                    isSidebar: isRegularWidth, whatsNewPanel: whatsNewPanel,
                    filterCount: filtersViewModel.totalCount
                ) {
                    reading.showListSheet(.filters)
                }
            case .bookmarks, .history:
                SavedPostsView(
                    navigationStore: reading, viewModel: bookmarksViewModel,
                    historyViewModel: place == .history ? historyViewModel : nil,
                    votingViewModel: votingViewModel, isSidebar: isRegularWidth
                )
            case .search:
                SearchView(navigationStore: reading, viewModel: feedViewModel,
                           votingViewModel: votingViewModel, isSidebar: isRegularWidth)
            }
        }
        .toolbar {
            ReadingToolbar(
                navigation: reading, username: sessionService.username,
                unreadCount: unreadCount
            )
        }
        .overlay(alignment: .trailing) {
            if isRegularWidth {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 1)
                    .ignoresSafeArea(edges: .vertical)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func detailColumn(_ reading: ReadingNavigation) -> some View {
        ReadingDetail(
            navigationStore: reading, feedViewModel: feedViewModel,
            votingViewModel: votingViewModel, profiles: profiles, isRegularWidth: isRegularWidth
        )
        .onGeometryChange(for: DetailGeometry.self, of: DetailGeometry.init) { geometry in
            // A folding window briefly reports a zero leading inset while rebuilding the bar.
            guard reading === navigationStore.current, isRegularWidth,
                  geometry.feedWidth > 0 || reading.columnVisibility == .detailOnly else { return }
            detailGeometry = geometry
        }
    }

    /// Lives above the split view because folding rebuilds everything inside its columns.
    private var safariPresenter: some View {
        GeometryReader { window in
            let insets = window.safeAreaInsets
            let width = window.size.width + insets.leading + insets.trailing
            // An iPhone Duo turns compact just before its window shrinks. Safari waits for the
            // window, because resizing it twice loses the reader's place.
            let isBesideFeed = isRegularWidth || width == detailGeometry.width
            let leadingInset = isBesideFeed && detailGeometry.feedWidth > insets.leading ? detailGeometry.feedWidth : 0
            SafariPresenter(url: navigationStore.current.safariURL, isBesideFeed: isBesideFeed) {
                navigationStore.current.safariURL = nil
                if isRegularWidth && navigationStore.current.detailRoot == nil {
                    navigationStore.current.columnVisibility = .all
                }
            }
                .padding(.leading, leadingInset)
                .ignoresSafeArea()
        }
        .allowsHitTesting(navigationStore.current.safariURL != nil)
    }

    private func dismissWhatsNew() {
        // Swipe-to-dismiss should also hide this version's feed panel.
        whatsNewCoordinator.markWhatsNewShown()
        withAnimation(.default) {
            showWhatsNewPanel = false
        }
    }

    private func openWidgetPost(_ request: NavigationStore.WidgetRequest) async {
        let feed = navigationStore.feed
        let id = request.id
        var post = feedViewModel.posts.first { $0.id == id }
        if post == nil, let story = WidgetSnapshot.load(request.source)?.stories.first(where: { $0.id == id }) {
            post = Post(id: id, url: story.url, title: story.title, age: "",
                        commentsCount: story.comments, by: story.by, score: story.score,
                        postType: request.source, upvoted: false, isBookmarked: request.source == .bookmarks)
        }
        // A displayed timeline can outlive its feed snapshot. Reuse the thread's load
        // to resolve the story without trusting an article URL from a deep link.
        if post == nil {
            let thread = feed.commentsViewModels.viewModel(postID: id, initialPost: nil)
            if thread.post == nil { await thread.loadComments() }
            post = thread.post
        }
        guard !Task.isCancelled, feed.widgetRequest == request else { return }
        // Close any open In-App Browser before navigating or presenting a new article,
        // otherwise the old SFSafariViewController remains on top of the new destination.
        feed.safariURL = nil
        await LinkOpener.dismissInAppBrowser()
        guard !Task.isCancelled, feed.widgetRequest == request else { return }
        feed.widgetRequest = nil
        guard let post, HackerNewsConstants.isItemURL(post.url) ||
                ["http", "https"].contains(post.url.scheme?.lowercased()) else {
            feed.showPost(withId: id)
            return
        }
        feedViewModel.openPost(post, presentation: request.presentation, in: feed, isSidebar: isRegularWidth)
    }
}

/// On iPad the content column can shift the detail frame. A balanced split can inset it instead.
private struct DetailGeometry: Equatable {
    var width: CGFloat = 0
    var feedWidth: CGFloat = 0
}

extension DetailGeometry {
    init(_ proxy: GeometryProxy) {
        // A balanced split can report the same list in both the global origin and
        // the safe area. The three-column iPad split only shifts the origin.
        feedWidth = max(proxy.frame(in: .global).minX, proxy.safeAreaInsets.leading)
        width = proxy.size.width + feedWidth + proxy.safeAreaInsets.trailing
    }
}
