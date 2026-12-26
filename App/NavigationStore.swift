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
    case profile(String, replies: Bool = false)
    case comments(postID: Int, target: Int? = nil)
    case postBrowser(post: Post, presentation: PostLinkPresentation)
    case web(URL)
}

@MainActor
@Observable
class NavigationStore: NavigationStoreProtocol, ProfileNavigation {
    var selectedPost: Domain.Post?
    var selectedPostId: Int?
    var selectedPostType: Domain.PostType = .news
    var detailRoot: NavigationDetailDestination?
    var detailPath: [NavigationDetailDestination] = []
    /// A web link that Safari shows over the detail column of a wide window.
    var safariURL: URL?
    /// Which column a collapsed (compact-width) split view shows.
    var preferredCompactColumn: NavigationSplitViewColumn = .sidebar
    var showingLogin = false
    var showingSettings = false
    struct WidgetRequest: Equatable {
        let token = UUID()
        let id: Int
        let source: PostType
        let presentation: PostLinkPresentation
    }

    var widgetRequest: WidgetRequest?
    private var deepLinkTask: Task<Void, Never>?
    private var commentScrollAnchors: [Int: Int] = [:]
    private let settingsProvider: () -> SettingsUseCase
    private let prefersAdaptiveDarkModeSafari: () -> Bool
    private let usesSafariPresenter: () -> Bool
    private let dismissInAppBrowser: @MainActor () async -> Void

    init(
        settingsProvider: @escaping () -> SettingsUseCase = { DependencyContainer.shared.getSettingsUseCase() },
        prefersAdaptiveDarkModeSafari: @escaping () -> Bool = {
            if #available(iOS 27.3, *) { return true }
            return false
        },
        usesSafariPresenter: @escaping () -> Bool = {
            DeviceLayout.usesRegularWidthLayout || DeviceLayout.isIPhoneDuo
        },
        dismissInAppBrowser: @escaping @MainActor () async -> Void = { await LinkOpener.dismissInAppBrowser() }
    ) {
        self.settingsProvider = settingsProvider
        self.prefersAdaptiveDarkModeSafari = prefersAdaptiveDarkModeSafari
        self.usesSafariPresenter = usesSafariPresenter
        self.dismissInAppBrowser = dismissInAppBrowser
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
        widgetRequest = nil
        selectedPost = nil
        selectedPostId = nil
        detailRoot = nil
        detailPath.removeAll()
        safariURL = nil
        preferredCompactColumn = .sidebar
        commentScrollAnchors.removeAll()
    }

    func showInbox(_ username: String) {
        selectedPost = nil
        selectedPostId = nil
        showDetailRoot(.profile(username, replies: true))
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
        widgetRequest = nil
        detailPath.removeAll()
        safariURL = nil
        detailRoot = destination
        preferredCompactColumn = .detail
    }

    // MARK: - Deep Linking

    func handleOpenURL(_ url: URL) {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier,
              let scheme = url.scheme,
              scheme.localizedCaseInsensitiveCompare(bundleIdentifier) == .orderedSame,
              let view = url.host
        else {
            return
        }

        let parameters = parseParameters(from: url)

        switch view {
        case "widget":
            guard let id = parameters["id"].flatMap(Int.init), id > 0,
                  let source = parameters["source"].flatMap(PostType.init(rawValue:)) else { return }
            let request = WidgetRequest(
                id: id,
                source: source,
                presentation: parameters["open"] == "article" ? .collapsedBrowser : .expandedComments
            )
            showingSettings = false
            showingLogin = false
            safariURL = nil
            deepLinkTask?.cancel()
            // Dismiss any full-screen In-App Browser before assigning widgetRequest so
            // MainContentView is active when its `.task(id: widgetRequest)` observer runs.
            deepLinkTask = Task { @MainActor in
                await dismissInAppBrowser()
                guard !Task.isCancelled else { return }
                widgetRequest = request
            }
        case "item":
            if let idString = parameters["id"],
               let id = Int(idString), id > 0 {
                showingSettings = false
                showingLogin = false
                safariURL = nil
                deepLinkTask?.cancel()
                deepLinkTask = Task { @MainActor in
                    await dismissInAppBrowser()
                    guard !Task.isCancelled else { return }
                    showPost(withId: id)
                }
            }
        default:
            break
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
