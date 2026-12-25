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
        #expect(repository.dimReadPosts == true)
        #expect(repository.swipeCollapseThreads == true)
        #expect(repository.showNextCommentButton == false)
        #expect(repository.rememberFeedCategory == false)
        #expect(repository.linkBrowserMode == .customBrowser)

        repository.safariReaderMode = true
        repository.showThumbnails = false
        repository.dimReadPosts = false
        repository.swipeCollapseThreads = false
        repository.showNextCommentButton = true
        repository.linkBrowserMode = .systemBrowser
        repository.lastFeedCategory = .best

        #expect(repository.safariReaderMode == true)
        #expect(repository.showThumbnails == false)
        #expect(repository.dimReadPosts == false)
        #expect(repository.swipeCollapseThreads == false)
        #expect(repository.showNextCommentButton == true)
        #expect(repository.linkBrowserMode == .systemBrowser)
        #expect(repository.lastFeedCategory == .best)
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
