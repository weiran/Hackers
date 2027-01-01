//
//  NavigationStore.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import Observation
import Shared
import SwiftUI

/// A screen shown in the detail column of the root split view, either as its root or
/// pushed on top. The same model drives compact and regular widths, so the visible
/// screen survives size-class changes such as folding an iPhone Duo.
enum NavigationDetailDestination: Hashable {
    case profile(String)
    case comments(postID: Int, target: Int? = nil)
    case postBrowser(post: Post, presentation: PostLinkPresentation)
    case web(URL)
}

enum AppDestination: CaseIterable, Identifiable {
    case feed, bookmarks, history, search

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .feed: "Feed"
        case .bookmarks: "Bookmarks"
        case .history: "History"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .feed: "newspaper"
        case .bookmarks: "bookmark"
        case .history: "clock.arrow.circlepath"
        case .search: "magnifyingglass"
        }
    }
}

enum ListSheet: Identifiable, CaseIterable {
    case profile, replies, filters

    var id: Self { self }
}

/// Keep the four reading stacks alive independently of the current tab and window size.
@MainActor
@Observable
final class NavigationStore {
    let isPad: Bool
    let feed: ReadingNavigation
    private let bookmarks: ReadingNavigation
    private let history: ReadingNavigation
    private let search: ReadingNavigation
    var columnVisibility: NavigationSplitViewVisibility = .doubleColumn
    var showingWhatsNew = false
    private var sidebarRequested = false
    var destination: AppDestination = .feed {
        didSet {
            guard oldValue != destination else { return }
            navigation(for: oldValue).safariURL = nil
            deepLinkTask?.cancel()
            feed.widgetRequest = nil
        }
    }

    var current: ReadingNavigation { navigation(for: destination) }

    struct WidgetRequest: Equatable {
        let token = UUID()
        let id: Int
        let source: PostType
        let presentation: PostLinkPresentation
    }

    private var deepLinkTask: Task<Void, Never>?
    private let dismissInAppBrowser: @MainActor () async -> Void

    init(
        isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad,
        dismissInAppBrowser: @escaping @MainActor () async -> Void = { await LinkOpener.dismissInAppBrowser() }
    ) {
        self.isPad = isPad
        self.dismissInAppBrowser = dismissInAppBrowser
        let column: NavigationSplitViewColumn = isPad ? .content : .sidebar
        feed = ReadingNavigation(listColumn: column)
        bookmarks = ReadingNavigation(listColumn: column)
        history = ReadingNavigation(listColumn: column)
        search = ReadingNavigation(listColumn: column)
    }

    func navigation(for destination: AppDestination) -> ReadingNavigation {
        switch destination {
        case .feed: feed
        case .bookmarks: bookmarks
        case .history: history
        case .search: search
        }
    }

    func showSidebar(compact: Bool) {
        sidebarRequested = true
        columnVisibility = .all
        if compact { current.preferredCompactColumn = .sidebar }
    }

    // UIKit can request all three columns when the split first appears or rotates.
    func reconcileSidebar() {
        if columnVisibility == .all && !sidebarRequested {
            columnVisibility = .doubleColumn
        } else if columnVisibility == .doubleColumn {
            sidebarRequested = false
        }
    }

    func select(_ place: AppDestination) {
        sidebarRequested = false
        destination = place
        columnVisibility = .doubleColumn
        current.preferredCompactColumn = .content
    }

    func handleOpenURL(_ url: URL) {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier,
              url.scheme?.localizedCaseInsensitiveCompare(bundleIdentifier) == .orderedSame,
              let host = url.host else { return }
        let parameters = parseParameters(from: url)
        guard let id = parameters["id"].flatMap(Int.init), id > 0 else { return }

        let request: WidgetRequest?
        switch host {
        case "widget":
            guard let source = parameters["source"].flatMap(PostType.init(rawValue:)) else { return }
            request = WidgetRequest(
                id: id, source: source,
                presentation: parameters["open"] == "article" ? .collapsedBrowser : .expandedComments
            )
        case "item":
            request = nil
        default:
            return
        }

        deepLinkTask?.cancel()
        showingWhatsNew = false
        current.listSheet = nil
        current.showingSettings = false
        current.showingLogin = false
        current.safariURL = nil
        destination = .feed
        sidebarRequested = false
        columnVisibility = .doubleColumn
        feed.widgetRequest = nil
        // The in-app browser can cover the entire window while the Duo is folded.
        deepLinkTask = Task { [weak self, dismissInAppBrowser] in
            await dismissInAppBrowser()
            guard let self, !Task.isCancelled else { return }
            if let request {
                feed.widgetRequest = request
            } else {
                feed.showPost(withId: id)
            }
        }
    }

    private func parseParameters(from url: URL) -> [String: String] {
        var parameters: [String: String] = [:]
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.forEach {
            parameters[$0.name] = $0.value
        }
        return parameters
    }
}

@MainActor
@Observable
final class ReadingNavigation: NavigationStoreProtocol, ProfileNavigation {
    var selectedPost: Domain.Post?
    var selectedPostId: Int?
    var selectedPostType: Domain.PostType = .news
    var detailRoot: NavigationDetailDestination?
    var detailPath: [NavigationDetailDestination] = []
    /// A web link that Safari shows over the detail column of a wide window.
    var safariURL: URL?
    /// Which column a collapsed (compact-width) split view shows.
    var preferredCompactColumn: NavigationSplitViewColumn
    private let listColumn: NavigationSplitViewColumn
    @ObservationIgnored private var commentScrollAnchors: [Int: Int] = [:]
    var columnVisibility: NavigationSplitViewVisibility = .all
    @ObservationIgnored lazy var commentsViewModels = CommentsViewModelCache()
    @ObservationIgnored lazy var browserControllers = BrowserControllerCache()
    var showingLogin = false
    var showingSettings = false
    var listSheet: ListSheet?
    var widgetRequest: NavigationStore.WidgetRequest?
    private let settingsProvider: () -> SettingsUseCase
    private let prefersAdaptiveDarkModeSafari: () -> Bool
    private let usesSafariPresenter: () -> Bool

    init(
        listColumn: NavigationSplitViewColumn = .sidebar,
        settingsProvider: @escaping () -> SettingsUseCase = { DependencyContainer.shared.getSettingsUseCase() },
        prefersAdaptiveDarkModeSafari: @escaping () -> Bool = {
            if #available(iOS 27.3, *) { return true }
            return false
        },
        usesSafariPresenter: @escaping () -> Bool = {
            DeviceLayout.usesRegularWidthLayout || DeviceLayout.isIPhoneDuo
        }
    ) {
        self.listColumn = listColumn
        preferredCompactColumn = listColumn
        self.settingsProvider = settingsProvider
        self.prefersAdaptiveDarkModeSafari = prefersAdaptiveDarkModeSafari
        self.usesSafariPresenter = usesSafariPresenter
    }

    func showPost(_ post: Domain.Post) {
        selectedPost = post
        selectedPostId = post.id
        showDetailRoot(.comments(postID: post.id))
    }

    func showPostLink(_ post: Domain.Post, presentation: PostLinkPresentation) {
        guard !HackerNewsConstants.isItemURL(post.url) else {
            showPost(post)
            return
        }
        selectedPost = post
        selectedPostId = post.id
        showDetailRoot(.postBrowser(post: post, presentation: presentation))
    }

    #if DEBUG
    func showPostLinkForUITesting(_ post: Domain.Post, presentation: PostLinkPresentation) {
        showPostLink(post, presentation: presentation)
    }
    #endif

    func showPost(withId id: Int) {
        selectedPost = nil
        selectedPostId = id
        showDetailRoot(.comments(postID: id))
    }

    func clearSelection() {
        listSheet = nil
        widgetRequest = nil
        selectedPost = nil
        selectedPostId = nil
        detailRoot = nil
        detailPath.removeAll()
        safariURL = nil
        preferredCompactColumn = listColumn
        commentScrollAnchors.removeAll()
        commentsViewModels.removeAll()
        browserControllers.removeAll()
    }

    func showDiscussion(postID: Int, target: Int? = nil, fromList: Bool) {
        // A newly chosen reply takes precedence over the previous reading position in its story.
        if target != nil { commentScrollAnchors[postID] = nil }
        let destination = NavigationDetailDestination.comments(postID: postID, target: target)
        if fromList || detailRoot == nil {
            selectedPost = nil
            selectedPostId = postID
            showDetailRoot(destination)
        } else {
            detailPath.append(destination)
        }
    }

    func showProfile(_ username: String, fromFeed: Bool) {
        widgetRequest = nil
        let destination = NavigationDetailDestination.profile(username)
        if fromFeed || detailRoot == nil {
            selectedPost = nil
            selectedPostId = nil
            showDetailRoot(destination)
        } else {
            detailPath.append(destination)
        }
    }

    func showListSheet(_ sheet: ListSheet) {
        widgetRequest = nil
        listSheet = sheet
    }

    func showLogin() {
        widgetRequest = nil
        showingLogin = true
    }

    func showSettings() {
        widgetRequest = nil
        showingSettings = true
    }

    func selectPostType(_ type: Domain.PostType) {
        selectedPostType = type
        clearSelection()
    }

    /// Opens a link on top of the current detail screen: Hacker News items as comments,
    /// other web links in the in-app browser. Returns false when the caller needs
    /// to hand the link off to the system browser or Safari Services.
    @MainActor
    func openURLInPrimaryContext(_ url: URL, pushOntoDetailStack: Bool = true) -> Bool {
        guard url.scheme == "http" || url.scheme == "https" else { return false }

        let destination: NavigationDetailDestination
        if let itemID = HackerNewsConstants.itemID(from: url) {
            destination = .comments(postID: itemID)
        } else {
            let settings = settingsProvider()
            let mode = settings.linkBrowserMode
            guard mode != .systemBrowser else { return false }
            if LinkOpener.supportsSafariReader(in: mode) {
                if settings.safariReaderMode { return false }
                // Safari owns Adaptive Dark Mode. Wide windows show it over the detail
                // column, so it doesn't cover the feed.
                if prefersAdaptiveDarkModeSafari() {
                    guard usesSafariPresenter() else { return false }
                    // On a folded Duo, Safari is presented beneath the account sheet.
                    listSheet = nil
                    safariURL = url
                    return true
                }
            }
            destination = .web(url)
        }

        if pushOntoDetailStack, detailRoot != nil {
            detailPath.append(destination)
            preferredCompactColumn = .detail
        } else {
            showDetailRoot(destination)
        }
        return true
    }

    func commentScrollAnchor(for postID: Int) -> Int? {
        commentScrollAnchors[postID]
    }

    func setCommentScrollAnchor(_ commentID: Int?, for postID: Int) {
        commentScrollAnchors[postID] = commentID
    }

    /// Closes the top detail screen, returning to the feed when it was the root.
    func dismissDetail() {
        withAnimation(.easeInOut(duration: 0.25)) {
            if !detailPath.isEmpty {
                detailPath.removeLast()
            } else {
                clearSelection()
            }
        }
    }

    private func showDetailRoot(_ destination: NavigationDetailDestination) {
        listSheet = nil
        widgetRequest = nil
        detailPath.removeAll()
        safariURL = nil
        detailRoot = destination
        preferredCompactColumn = .detail
    }
}
