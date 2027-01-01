//
//  SettingsRepository.swift
//  Data
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import Foundation
import WebKit

public protocol UserDefaultsProtocol: Sendable {
    func object(forKey defaultName: String) -> Any?
    func bool(forKey defaultName: String) -> Bool
    func integer(forKey defaultName: String) -> Int
    func string(forKey defaultName: String) -> String?
    func set(_ value: Bool, forKey defaultName: String)
    func set(_ value: Int, forKey defaultName: String)
    func set(_ value: Any?, forKey defaultName: String)
}

extension UserDefaults: UserDefaultsProtocol {}

public final class SettingsRepository: SettingsUseCase, @unchecked Sendable {
    private let userDefaults: UserDefaultsProtocol

    public init(userDefaults: UserDefaultsProtocol = UserDefaults.standard) {
        self.userDefaults = userDefaults
        registerDefaults()
    }

    private func registerDefaults() {
        migrateLinkBrowserModeIfNeeded()
        migrateReadPostsDisplayIfNeeded()

        setDefaultIfNeeded(false, forKey: "safariReaderMode")
        setDefaultIfNeeded(LinkBrowserMode.customBrowser.rawValue, forKey: "linkBrowserMode")
        setDefaultIfNeeded(true, forKey: "ShowThumbnails")
        setDefaultIfNeeded(true, forKey: "RememberFeedCategory")
        setDefaultIfNeeded(TextSize.medium.rawValue, forKey: "textSize")
        setDefaultIfNeeded(true, forKey: "compactFeedDesign")
        setDefaultIfNeeded(true, forKey: "SwipeToCollapseThreads")
        setDefaultIfNeeded(false, forKey: "ShowNextCommentButton")
    }

    private func migrateReadPostsDisplayIfNeeded() {
        if let existing = userDefaults.string(forKey: "readPostsDisplay"),
           ReadPostsDisplay(rawValue: existing) != nil {
            return
        }

        if let legacyDimReadPosts = userDefaults.object(forKey: "DimReadPosts") as? Bool {
            let migrated: ReadPostsDisplay = legacyDimReadPosts ? .dim : .show
            userDefaults.set(migrated.rawValue, forKey: "readPostsDisplay")
            return
        }

        userDefaults.set(ReadPostsDisplay.dim.rawValue, forKey: "readPostsDisplay")
    }

    private func migrateLinkBrowserModeIfNeeded() {
        if let existing = userDefaults.object(forKey: "linkBrowserMode") as? Int,
           LinkBrowserMode(rawValue: existing) != nil {
            return
        }

        if let legacyOpenInDefaultBrowser = userDefaults.object(forKey: "openInDefaultBrowser") as? Bool {
            // Legacy behavior:
            // - System Browser stays system browser
            // - Keep in-app users on the in-app browser
            let mode: LinkBrowserMode = legacyOpenInDefaultBrowser ? .systemBrowser : .inAppBrowser
            userDefaults.set(mode.rawValue, forKey: "linkBrowserMode")
            return
        }

        // New installs default to the custom browser.
        userDefaults.set(LinkBrowserMode.customBrowser.rawValue, forKey: "linkBrowserMode")
    }

    private func setDefaultIfNeeded(_ value: Any, forKey key: String) {
        guard userDefaults.object(forKey: key) == nil else { return }
        userDefaults.set(value, forKey: key)
    }

    public var safariReaderMode: Bool {
        get {
            userDefaults.bool(forKey: "safariReaderMode")
        }
        set {
            userDefaults.set(newValue, forKey: "safariReaderMode")
        }
    }

    public var linkBrowserMode: LinkBrowserMode {
        get {
            LinkBrowserMode(rawValue: userDefaults.integer(forKey: "linkBrowserMode")) ?? .inAppBrowser
        }
        set {
            userDefaults.set(newValue.rawValue, forKey: "linkBrowserMode")
        }
    }

    public var showThumbnails: Bool {
        get {
            userDefaults.bool(forKey: "ShowThumbnails")
        }
        set {
            userDefaults.set(newValue, forKey: "ShowThumbnails")
        }
    }

    public var tapToOpen: TapToOpen {
        get { userDefaults.string(forKey: "tapToOpen").flatMap(TapToOpen.init(rawValue:)) ?? .comments }
        set { userDefaults.set(newValue.rawValue, forKey: "tapToOpen") }
    }

    public var rememberFeedCategory: Bool {
        get {
            userDefaults.bool(forKey: "RememberFeedCategory")
        }
        set {
            userDefaults.set(newValue, forKey: "RememberFeedCategory")
            if newValue == false {
                userDefaults.set(nil, forKey: "LastFeedCategory")
            }
        }
    }

    public var lastFeedCategory: PostType? {
        get {
            guard let rawValue = userDefaults.string(forKey: "LastFeedCategory") else { return nil }
            return PostType(rawValue: rawValue)
        }
        set {
            userDefaults.set(newValue?.rawValue, forKey: "LastFeedCategory")
        }
    }

    public var textSize: TextSize {
        get {
            let rawValue = userDefaults.integer(forKey: "textSize")
            return TextSize(rawValue: rawValue) ?? .medium
        }
        set {
            userDefaults.set(newValue.rawValue, forKey: "textSize")
        }
    }

    public var compactFeedDesign: Bool {
        get {
            userDefaults.bool(forKey: "compactFeedDesign")
        }
        set {
            userDefaults.set(newValue, forKey: "compactFeedDesign")
        }
    }

    public var readPostsDisplay: ReadPostsDisplay {
        get {
            userDefaults.string(forKey: "readPostsDisplay")
                .flatMap(ReadPostsDisplay.init(rawValue:)) ?? .dim
        }
        set {
            userDefaults.set(newValue.rawValue, forKey: "readPostsDisplay")
        }
    }

    public var swipeCollapseThreads: Bool {
        get {
            userDefaults.bool(forKey: "SwipeToCollapseThreads")
        }
        set {
            userDefaults.set(newValue, forKey: "SwipeToCollapseThreads")
        }
    }

    public var showNextCommentButton: Bool {
        get {
            userDefaults.bool(forKey: "ShowNextCommentButton")
        }
        set {
            userDefaults.set(newValue, forKey: "ShowNextCommentButton")
        }
    }

    public func clearCache() async {
        // Only clear caches we can actually control, and keep this set in sync with
        // cacheUsageBytes() so the reported figure and the reclaimed space match.

        // 1. URLCache: backs AsyncImage thumbnails and URLSession.shared responses.
        URLCache.shared.removeAllCachedResponses()

        // 2. WKWebView persistent website data (HTTP cache, IndexedDB, local storage,
        //    cookies, etc.) left behind by the in-app article browser. This is the only
        //    cache the app produces that grows without bound, so it is the main target.
        await clearWebsiteData()
    }

    @MainActor
    private func clearWebsiteData() async {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: .distantPast
            ) {
                continuation.resume()
            }
        }
    }

    public func cacheUsageBytes() async -> Int64 {
        var total: Int64 = 0

        // URLCache on-disk usage (exact, capped, under our control).
        total += Int64(URLCache.shared.currentDiskUsage)

        // WKWebView website data on disk. There is no public byte API on
        // WKWebsiteDataStore, so we measure its backing directory directly.
        // This is the same data clearCache() purges above.
        if let webKitURL = webKitDirectoryURL() {
            total += directorySize(at: webKitURL)
        }

        return total
    }

    private func webKitDirectoryURL() -> URL? {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        return library?.appendingPathComponent("WebKit", isDirectory: true)
    }

    private func directorySize(at url: URL) -> Int64 {
        let fileManager = FileManager.default
        let resourceKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey
        ]
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: resourceKeys),
                  values.isRegularFile == true
            else { continue }
            if let size = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
                total += Int64(size)
            }
        }
        return total
    }
}
