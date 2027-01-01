//
//  SettingsUseCase.swift
//  Domain
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Foundation

public enum TextSize: Int, CaseIterable, Sendable {
    case extraSmall = 0
    case small = 1
    case medium = 2
    case large = 3
    case extraLarge = 4

    public var displayName: String {
        switch self {
        case .extraSmall: "Extra Small"
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }

    public var scaleFactor: CGFloat {
        switch self {
        case .extraSmall: 0.8
        case .small: 0.9
        case .medium: 1.0
        case .large: 1.1
        case .extraLarge: 1.2
        }
    }
}

public enum TapToOpen: String, Sendable {
    case comments
    case article
}

public enum ReadPostsDisplay: String, CaseIterable, Sendable {
    case show
    case dim
    case hide

    public var displayName: String {
        switch self {
        case .show: "Show Normally"
        case .dim: "Dim"
        case .hide: "Hide on Refresh"
        }
    }

    public var dimsReadPosts: Bool {
        self != .show
    }

    public var hidesReadPosts: Bool {
        self == .hide
    }
}

public protocol SettingsUseCase: AnyObject, Sendable {
    var safariReaderMode: Bool { get set }
    var linkBrowserMode: LinkBrowserMode { get set }
    var showThumbnails: Bool { get set }
    var tapToOpen: TapToOpen { get set }
    var rememberFeedCategory: Bool { get set }
    var lastFeedCategory: PostType? { get set }
    var textSize: TextSize { get set }
    var compactFeedDesign: Bool { get set }
    var readPostsDisplay: ReadPostsDisplay { get set }
    var swipeCollapseThreads: Bool { get set }
    var showNextCommentButton: Bool { get set }
    func clearCache() async
    func cacheUsageBytes() async -> Int64
}

public enum LinkBrowserMode: Int, CaseIterable, Sendable {
    case inAppBrowser = 0
    case customBrowser = 1
    case systemBrowser = 2
}
