//
//  SettingsViewModel.swift
//  Settings
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import Foundation
import Observation
import Shared

@MainActor
@Observable
public final class SettingsViewModel: @unchecked Sendable {
    private var settingsUseCase: any SettingsUseCase
    private let historyController: HistoryController
    private var hasLoadedSettings = false

    public var safariReaderMode: Bool = false {
        didSet { propagateChangesIfNeeded(\.safariReaderMode, safariReaderMode) }
    }

    public var linkBrowserMode: LinkBrowserMode = .inAppBrowser {
        didSet { propagateChangesIfNeeded(\.linkBrowserMode, linkBrowserMode) }
    }

    public var showThumbnails: Bool = true {
        didSet { propagateChangesIfNeeded(\.showThumbnails, showThumbnails) }
    }

    public var tapToOpen: TapToOpen = .comments {
        didSet { if hasLoadedSettings { settingsUseCase.tapToOpen = tapToOpen } }
    }

    public var rememberFeedCategory: Bool = false {
        didSet { propagateChangesIfNeeded(\.rememberFeedCategory, rememberFeedCategory) }
    }

    public var textSize: TextSize = .medium {
        didSet { propagateChangesIfNeeded(\.textSize, textSize) }
    }

    public var compactFeedDesign: Bool = false {
        didSet { propagateChangesIfNeeded(\.compactFeedDesign, compactFeedDesign) }
    }

    public var dimReadPosts: Bool = true {
        didSet { propagateChangesIfNeeded(\.dimReadPosts, dimReadPosts) }
    }

    public var swipeCollapseThreads: Bool = true {
        didSet { propagateChangesIfNeeded(\.swipeCollapseThreads, swipeCollapseThreads) }
    }

    public var showNextCommentButton: Bool = true {
        didSet { propagateChangesIfNeeded(\.showNextCommentButton, showNextCommentButton) }
    }

    public var cacheUsageText: String = "Calculating…"

    public init(
        settingsUseCase: any SettingsUseCase = DependencyContainer.shared.getSettingsUseCase(),
        historyController: HistoryController? = nil
    ) {
        self.settingsUseCase = settingsUseCase
        self.historyController = historyController ?? DependencyContainer.shared.makeHistoryController()
        loadSettings()
        refreshCacheUsage()
    }

    private func loadSettings() {
        safariReaderMode = settingsUseCase.safariReaderMode
        linkBrowserMode = settingsUseCase.linkBrowserMode
        showThumbnails = settingsUseCase.showThumbnails
        tapToOpen = settingsUseCase.tapToOpen
        rememberFeedCategory = settingsUseCase.rememberFeedCategory
        textSize = settingsUseCase.textSize
        compactFeedDesign = settingsUseCase.compactFeedDesign
        dimReadPosts = settingsUseCase.dimReadPosts
        swipeCollapseThreads = settingsUseCase.swipeCollapseThreads
        showNextCommentButton = settingsUseCase.showNextCommentButton

        hasLoadedSettings = true
    }

    private func propagateChangesIfNeeded(_ keyPath: KeyPath<SettingsViewModel, Bool>, _ value: Bool) {
        guard hasLoadedSettings else { return }
        switch keyPath {
        case \.safariReaderMode:
            settingsUseCase.safariReaderMode = value
        case \.showThumbnails:
            settingsUseCase.showThumbnails = value
        case \.rememberFeedCategory:
            settingsUseCase.rememberFeedCategory = value
        case \.compactFeedDesign:
            settingsUseCase.compactFeedDesign = value
        case \.dimReadPosts:
            settingsUseCase.dimReadPosts = value
        case \.swipeCollapseThreads:
            settingsUseCase.swipeCollapseThreads = value
        case \.showNextCommentButton:
            settingsUseCase.showNextCommentButton = value
        default:
            break
        }
    }

    private func propagateChangesIfNeeded(
        _ keyPath: KeyPath<SettingsViewModel, LinkBrowserMode>,
        _ value: LinkBrowserMode
    ) {
        guard hasLoadedSettings else { return }
        switch keyPath {
        case \.linkBrowserMode:
            settingsUseCase.linkBrowserMode = value
        default:
            break
        }
    }

    private func propagateChangesIfNeeded(_ keyPath: KeyPath<SettingsViewModel, TextSize>, _ value: TextSize) {
        guard hasLoadedSettings else { return }
        switch keyPath {
        case \.textSize:
            settingsUseCase.textSize = value
        default:
            break
        }
    }

    // User actions
    public func clearCache() {
        Task { [weak self] in
            guard let self else { return }
            await settingsUseCase.clearCache()
            await MainActor.run { self.refreshCacheUsage() }
        }
    }

    public func clearHistory() {
        Task { [historyController] in
            await historyController.clear()
        }
    }

    public func refreshCacheUsage() {
        Task { [weak self] in
            guard let self else { return }
            let bytes = await settingsUseCase.cacheUsageBytes()
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            await MainActor.run { self.cacheUsageText = formatted }
        }
    }
}
