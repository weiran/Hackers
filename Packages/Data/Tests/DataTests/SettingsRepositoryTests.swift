//
//  SettingsRepositoryTests.swift
//  DataTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

@testable import Data
@testable import Domain
import Foundation
import Testing

@Suite("SettingsRepository Tests")
struct SettingsRepositoryTests {
    let mockUserDefaults = MockUserDefaults()
    var settingsRepository: SettingsRepository {
        SettingsRepository(userDefaults: mockUserDefaults)
    }

    final class MockUserDefaults: UserDefaultsProtocol, @unchecked Sendable {
        private var storage: [String: Any] = [:]
        private let lock = NSLock()

        func object(forKey defaultName: String) -> Any? {
            lock.lock(); defer { lock.unlock() }
            return storage[defaultName]
        }

        func bool(forKey defaultName: String) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return storage[defaultName] as? Bool ?? false
        }

        func integer(forKey defaultName: String) -> Int {
            lock.lock(); defer { lock.unlock() }
            return storage[defaultName] as? Int ?? 0
        }

        func string(forKey defaultName: String) -> String? {
            lock.lock(); defer { lock.unlock() }
            return storage[defaultName] as? String
        }

        func set(_ value: Bool, forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            storage[defaultName] = value
        }

        func set(_ value: Int, forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            storage[defaultName] = value
        }

        func set(_ value: Any?, forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            storage[defaultName] = value
        }

        func removeObject(forKey defaultName: String) {
            lock.lock(); defer { lock.unlock() }
            storage.removeValue(forKey: defaultName)
        }
    }

    @Test("Default settings match product defaults and persist updates")
    func defaultsAndPersistenceRoundTrip() {
        let repository = settingsRepository

        #expect(repository.safariReaderMode == false)
        #expect(repository.readPostsDisplay == .dim)
        #expect(repository.swipeCollapseThreads == true)
        #expect(repository.showNextCommentButton == false)
        #expect(repository.rememberFeedCategory == true)
        #expect(repository.linkBrowserMode == .customBrowser)

        repository.safariReaderMode = true
        repository.showThumbnails = false
        repository.readPostsDisplay = .hide
        repository.swipeCollapseThreads = false
        repository.showNextCommentButton = true
        repository.linkBrowserMode = .systemBrowser
        repository.lastFeedCategory = .best

        #expect(repository.safariReaderMode == true)
        #expect(repository.showThumbnails == false)
        #expect(repository.readPostsDisplay == .hide)
        #expect(repository.swipeCollapseThreads == false)
        #expect(repository.showNextCommentButton == true)
        #expect(repository.linkBrowserMode == .systemBrowser)
        #expect(repository.lastFeedCategory == .best)

        repository.readPostsDisplay = .show
        #expect(repository.readPostsDisplay == .show)
    }

    @Test("Read Posts migrates legacy DimReadPosts preference and preserves new values")
    func readPostsDisplayMigration() {
        let legacyDimOnDefaults = MockUserDefaults()
        legacyDimOnDefaults.set(true, forKey: "DimReadPosts")
        let dimOnRepo = SettingsRepository(userDefaults: legacyDimOnDefaults)
        #expect(dimOnRepo.readPostsDisplay == .dim)
        #expect(legacyDimOnDefaults.string(forKey: "readPostsDisplay") == ReadPostsDisplay.dim.rawValue)

        let legacyDimOffDefaults = MockUserDefaults()
        legacyDimOffDefaults.set(false, forKey: "DimReadPosts")
        let dimOffRepo = SettingsRepository(userDefaults: legacyDimOffDefaults)
        #expect(dimOffRepo.readPostsDisplay == .show)
        #expect(legacyDimOffDefaults.string(forKey: "readPostsDisplay") == ReadPostsDisplay.show.rawValue)

        // Existing new setting is not overwritten even if legacy key remains present.
        let migratedDefaults = MockUserDefaults()
        migratedDefaults.set(false, forKey: "DimReadPosts")
        migratedDefaults.set(ReadPostsDisplay.hide.rawValue, forKey: "readPostsDisplay")
        let migratedRepo = SettingsRepository(userDefaults: migratedDefaults)
        #expect(migratedRepo.readPostsDisplay == .hide)

        // Corrupt stored value falls back safely to default (.dim) when no legacy key exists.
        let corruptDefaults = MockUserDefaults()
        corruptDefaults.set("unexpected", forKey: "readPostsDisplay")
        let corruptRepo = SettingsRepository(userDefaults: corruptDefaults)
        #expect(corruptRepo.readPostsDisplay == .dim)

        // Corrupt stored value with legacy DimReadPosts=false migrates from legacy key.
        let corruptWithLegacyDefaults = MockUserDefaults()
        corruptWithLegacyDefaults.set(false, forKey: "DimReadPosts")
        corruptWithLegacyDefaults.set("unexpected", forKey: "readPostsDisplay")
        let corruptWithLegacyRepo = SettingsRepository(userDefaults: corruptWithLegacyDefaults)
        #expect(corruptWithLegacyRepo.readPostsDisplay == .show)
    }

    @Test("Disabling remember feed category clears the stored category")
    func rememberFeedCategoryClearsStoredCategoryWhenDisabled() {
        let repository = settingsRepository

        repository.rememberFeedCategory = true
        repository.lastFeedCategory = .ask
        repository.rememberFeedCategory = false

        #expect(repository.rememberFeedCategory == false)
        #expect(repository.lastFeedCategory == nil)
        #expect(mockUserDefaults.string(forKey: "LastFeedCategory") == nil)
    }

    @Test("Tap to Open defaults to comments and persists independently of the link browser")
    func tapToOpen() {
        let repository = settingsRepository
        #expect(repository.tapToOpen == .comments)
        repository.linkBrowserMode = .systemBrowser
        repository.tapToOpen = .article
        #expect(settingsRepository.tapToOpen == .article)
        #expect(settingsRepository.linkBrowserMode == .systemBrowser)
        mockUserDefaults.set("unknown", forKey: "tapToOpen")
        #expect(settingsRepository.tapToOpen == .comments)
    }

    @Test("Concurrent access")
    func concurrentAccess() async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 10 {
                group.addTask {
                    settingsRepository.safariReaderMode = true
                    settingsRepository.linkBrowserMode = .customBrowser
                }
            }
        }

        #expect(settingsRepository.safariReaderMode == true)
        #expect(settingsRepository.linkBrowserMode == .customBrowser)
    }

    @Test("Cache usage counts the WebKit website data directory")
    func cacheUsageCountsWebKitDirectory() async throws {
        let repository = SettingsRepository()
        let webKitDir = try webKitDirectoryURL()
        let markerDir = webKitDir.appendingPathComponent("CacheUsageTest", isDirectory: true)
        let markerFile = markerDir.appendingPathComponent("cache-usage-marker.bin")

        try? FileManager.default.createDirectory(at: markerDir, withIntermediateDirectories: true)
        let payload = Data(count: 256 * 1024)
        try payload.write(to: markerFile)
        defer { try? FileManager.default.removeItem(at: markerDir) }

        let bytes = await repository.cacheUsageBytes()
        #expect(bytes >= 256 * 1024)
    }

    @Test("Clearing cache runs both URLCache and WKWebView purge without throwing")
    func clearCacheRunsBothPurges() async {
        let repository = SettingsRepository()
        let url = URL(string: "https://example.com/clear-cache-test")!
        let response = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 8, textEncodingName: nil)
        URLCache.shared.storeCachedResponse(
            CachedURLResponse(response: response, data: Data(count: 32 * 1024)),
            for: URLRequest(url: url)
        )
        defer { URLCache.shared.removeCachedResponse(for: URLRequest(url: url)) }

        await repository.clearCache()

        #expect(URLCache.shared.cachedResponse(for: URLRequest(url: url)) == nil)
    }

    private func webKitDirectoryURL() throws -> URL {
        let library = try #require(
            FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        )
        return library.appendingPathComponent("WebKit", isDirectory: true)
    }
}
