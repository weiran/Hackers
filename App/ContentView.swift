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
    @State private var libraryViewModel = FeedViewModel(library: true)
    @State private var historyViewModel: HistoryViewModel
    @State private var detailGeometry = DetailGeometry()
    @State private var compactBarID = UUID()
    @State private var showWhatsNewPanel = false

    private var unreadCount: Int {
        guard let username = sessionService.username, inbox.username == username else { return 0 }
        return inbox.unread.count
    }

    private var effectiveHorizontalSizeClass: UserInterfaceSizeClass? {
        #if DEBUG
        if let override = UITestSizeClassOverride.shared.horizontalSizeClass {
            return override
        }
        #endif
        return horizontalSizeClass
    }

    private var isRegularWidth: Bool {
        effectiveHorizontalSizeClass == .regular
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
        let isPresentingModal = current.showingLogin || current.showingSettings || navigationStore.showingWhatsNew
        Group {
            if navigationStore.isPad {
                padNavigation
            } else {
                phoneNavigation
            }
        }
        .overlay { safariPresenter }
        .environment(\.horizontalSizeClass, effectiveHorizontalSizeClass)
        .textScaling(for: settingsViewModel.textSize)
        .buttonStyle(AppDefaultButtonStyle())
        .accentColor(.accentColor)
        .onChange(of: isRegularWidth, initial: true) { wasRegular, isRegular in
            DeviceLayout.hasRegularWidthWindow = isRegular
            // The compact navigation bar needs a fresh host for the system Back button.
            // Preserve that host on unfold so the native Share and Next controls can move.
            if DeviceLayout.isIPhoneDuo, wasRegular, !isRegular { compactBarID = UUID() }
        }
        .onChange(of: navigationStore.destination, initial: true) { _, _ in
            votingViewModel.navigationStore = navigationStore.current
        }
        .onChange(of: sessionService.username) { _, _ in
            navigationStore.navigation(for: .you).clearSelection()
        }
        .task(id: navigationStore.feed.widgetRequest) {
            guard let request = navigationStore.feed.widgetRequest else { return }
            await openWidgetPost(request)
        }
        .toastOverlay(toastPresenter, isActive: !isPresentingModal)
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
                .badge(place == .you ? unreadCount : 0)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func phoneSplit(for place: AppDestination) -> some View {
        @Bindable var reading = navigationStore.navigation(for: place)
        let hidesTabs = !isRegularWidth && reading.preferredCompactColumn == .detail
        return NavigationSplitView(
            columnVisibility: $reading.columnVisibility,
            preferredCompactColumn: $reading.preferredCompactColumn
        ) {
            primaryColumn(place, reading: reading)
        } detail: {
            detailColumn(reading)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbarVisibility(hidesTabs ? .hidden : .automatic, for: .tabBar)
        .environment(\.profileNavigation, reading)
    }

    private var unreadBadgeDescription: Text {
        switch unreadCount {
        case 0: Text("")
        case 1: Text("1 unread reply")
        default: Text("\(unreadCount) unread replies")
        }
    }

    private var padNavigation: some View {
        @Bindable var reading = navigationStore.current
        return NavigationSplitView(
            columnVisibility: $navigationStore.columnVisibility,
            preferredCompactColumn: $reading.preferredCompactColumn
        ) {
            DestinationSidebar(store: navigationStore, unreadCount: unreadCount)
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
                            .badge(unreadCount)
                            .accessibilityValue(unreadBadgeDescription)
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
                    isSidebar: isRegularWidth, whatsNewPanel: whatsNewPanel
                )
            case .library:
                LibraryView(navigationStore: reading, viewModel: libraryViewModel,
                            historyViewModel: historyViewModel,
                            votingViewModel: votingViewModel, isSidebar: isRegularWidth)
            case .you:
                YouView(repository: profiles, feed: feedViewModel, voting: votingViewModel, navigation: reading)
            case .search:
                SearchView(navigationStore: reading, viewModel: feedViewModel,
                           votingViewModel: votingViewModel, isSidebar: isRegularWidth)
            }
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
        // A compact custom browser hosts its own sheet and gesture recognizers.
        let usesSheet: Bool
        if case .postBrowser = reading.detailRoot {
            usesSheet = !isRegularWidth
        } else {
            usesSheet = false
        }
        return ReadingDetail(
            navigationStore: reading, feedViewModel: feedViewModel,
            votingViewModel: votingViewModel, profiles: profiles, isRegularWidth: isRegularWidth
        )
        .id(usesSheet)
        .id(compactBarID)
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

private struct DestinationSidebar: View {
    let store: NavigationStore
    let unreadCount: Int

    var body: some View {
        List(AppDestination.allCases) { place in
            Button {
                withAnimation { store.select(place) }
            } label: {
                Label {
                    Text(place.title)
                } icon: {
                    Image(systemName: place.symbol).foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .badge(place == .you ? unreadCount : 0)
            .accessibilityAddTraits(store.destination == place ? .isSelected : [])
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(store.destination == place ? Color(uiColor: .tertiarySystemFill) : .clear)
            )
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Hide Sidebar", systemImage: "sidebar.left") {
                    withAnimation { store.select(store.destination) }
                }
            }
        }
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
