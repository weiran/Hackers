#if DEBUG
import Data
import Domain
import Foundation
import Shared
import SwiftUI

private final class UITestUserDefaults: UserDefaultsProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Any] = [:]

    func object(forKey defaultName: String) -> Any? {
        lock.withLock { storage[defaultName] }
    }

    func bool(forKey defaultName: String) -> Bool {
        lock.withLock { storage[defaultName] as? Bool ?? false }
    }

    func integer(forKey defaultName: String) -> Int {
        lock.withLock { storage[defaultName] as? Int ?? 0 }
    }

    func string(forKey defaultName: String) -> String? {
        lock.withLock { storage[defaultName] as? String }
    }

    func set(_ value: Bool, forKey defaultName: String) {
        lock.withLock { storage[defaultName] = value }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
    }

    func set(_ value: Int, forKey defaultName: String) {
        lock.withLock { storage[defaultName] = value }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
    }

    func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock { storage[defaultName] = value }
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
    }
}

final class UITestHistoryKeyValueStore: UbiquitousKeyValueStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL?
    private var storage: [String: Data]

    init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? PropertyListDecoder().decode([String: Data].self, from: data) {
            storage = decoded
        } else {
            storage = [:]
        }
    }

    static func fromEnvironment() -> UITestHistoryKeyValueStore {
        let storageID = ProcessInfo.processInfo.environment["UITEST_HISTORY_STORAGE"]
            .flatMap(UUID.init(uuidString:))
        let fileURL = storageID.map { id in
            URL.applicationSupportDirectory.appending(path: "uitest-history-\(id.uuidString).plist")
        }
        return UITestHistoryKeyValueStore(fileURL: fileURL)
    }

    func data(forKey defaultName: String) -> Data? {
        lock.withLock { storage[defaultName] }
    }

    func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock {
            if let data = value as? Data {
                storage[defaultName] = data
            } else if value == nil {
                storage.removeValue(forKey: defaultName)
            }
        }
    }

    func synchronize() -> Bool {
        guard let fileURL else { return true }
        return lock.withLock {
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let data = try PropertyListEncoder().encode(storage)
                try data.write(to: fileURL, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }
}

final class UITestSettingsUseCase: SettingsUseCase, @unchecked Sendable {
    private let settingsRepository: SettingsRepository

    var safariReaderMode: Bool {
        didSet { print("UI fixture Reader setting changed to \(safariReaderMode)") }
    }
    var linkBrowserMode: LinkBrowserMode
    var showThumbnails: Bool
    var tapToOpen: TapToOpen = .comments {
        didSet { NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil) }
    }
    var rememberFeedCategory = false
    var lastFeedCategory: PostType?
    var textSize: TextSize = .medium
    var compactFeedDesign = false {
        // FeedViewModel observes the notification normally emitted by UserDefaults.
        didSet { NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil) }
    }
    var readPostsDisplay: ReadPostsDisplay {
        get { settingsRepository.readPostsDisplay }
        set { settingsRepository.readPostsDisplay = newValue }
    }
    var swipeCollapseThreads = true
    var showNextCommentButton = true

    init() {
        guard let configuration = UITestingBootstrap.configuration else {
            preconditionFailure("UI-test settings require an active launch configuration")
        }
        let defaults = UITestUserDefaults()
        if let legacyDimReadPosts = configuration.legacyDimReadPosts {
            defaults.set(legacyDimReadPosts, forKey: "DimReadPosts")
        }
        settingsRepository = SettingsRepository(userDefaults: defaults)
        if configuration.legacyDimReadPosts == nil {
            settingsRepository.readPostsDisplay = configuration.readPostsDisplay
        }
        linkBrowserMode = configuration.browserMode
        showThumbnails = configuration.showThumbnails
        safariReaderMode = configuration.safariReaderMode
    }

    func clearCache() async {}

    func cacheUsageBytes() async -> Int64 {
        0
    }
}

final class UITestBookmarksUseCase: BookmarksUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var postsByID: [Int: Post] = [:]

    func bookmarkedIDs() async -> Set<Int> {
        lock.withLock { Set(postsByID.keys) }
    }

    func bookmarkedPosts() async -> [Post] {
        lock.withLock { Array(postsByID.values).sorted { $0.id < $1.id } }
    }

    func toggleBookmark(post: Post) async throws -> Bool {
        lock.withLock {
            if postsByID[post.id] == nil {
                postsByID[post.id] = post
                return true
            }
            postsByID[post.id] = nil
            return false
        }
    }
}

final class UITestReadStatusUseCase: ReadStatusUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var readIDs: Set<Int>

    init() {
        readIDs = UITestingBootstrap.configuration?.readPostIDs ?? []
    }

    func readPostIDs() async -> Set<Int> {
        lock.withLock { readIDs }
    }

    func markPostRead(id: Int) async {
        lock.withLock {
            _ = readIDs.insert(id)
        }
    }
}

final class UITestStoryFiltersUseCase: StoryFiltersUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var currentFilters: StoryFilters = .empty

    func filters() async -> StoryFilters {
        lock.withLock { currentFilters }
    }

    func addPhrase(_ phrase: String) async throws -> StoryFilters {
        lock.withLock {
            currentFilters = currentFilters.addingPhrase(phrase)
            return currentFilters
        }
    }

    func removePhrase(_ phrase: String) async throws -> StoryFilters {
        lock.withLock {
            currentFilters = currentFilters.removingPhrase(phrase)
            return currentFilters
        }
    }

    func addDomain(_ domain: String) async throws -> StoryFilters {
        lock.withLock {
            currentFilters = currentFilters.addingDomain(domain)
            return currentFilters
        }
    }

    func removeDomain(_ domain: String) async throws -> StoryFilters {
        lock.withLock {
            currentFilters = currentFilters.removingDomain(domain)
            return currentFilters
        }
    }
}

final class UITestAuthenticationUseCase: AuthenticationUseCase, @unchecked Sendable {
    private let lock = NSLock()
    private var user: User?

    /// Launches with an established session so authenticated flows (voting, account
    /// settings) can be exercised without driving the login form first.
    init(initiallyAuthenticated: Bool = false) {
        if initiallyAuthenticated {
            user = User(username: "ui-user", karma: 1_337, joined: Date(timeIntervalSince1970: 1_700_000_000))
        }
    }

    func authenticate(username: String, password: String) async throws {
        guard username == "ui-user", password == "password" else {
            throw HackersKitError.authenticationError(error: .badCredentials)
        }
        lock.withLock {
            user = User(username: username, karma: 1_337, joined: Date(timeIntervalSince1970: 1_700_000_000))
        }
    }

    func logout() async throws {
        lock.withLock { user = nil }
    }

    func isAuthenticated() async -> Bool {
        lock.withLock { user != nil }
    }

    func getCurrentUser() async -> User? {
        lock.withLock { user }
    }
}

final class UITestVotingStateProvider: VoteUseCase,
    VotingStateProvider,
    CommentVotingStateProvider,
    @unchecked Sendable {
    private let lock = NSLock()
    private var upvotedIDs: Set<Int> = []

    /// Matches the perceived latency of a real Hacker News vote request so voting
    /// UI exercises the in-flight spinner state instead of completing instantly.
    private static let voteLatency: UInt64 = 600_000_000

    private func simulateVoteLatency() async {
        try? await Task.sleep(nanoseconds: Self.voteLatency)
    }

    func votingState(for item: any Votable) -> VotingState {
        let isUpvoted = lock.withLock { upvotedIDs.contains(item.id) || item.upvoted }
        let score = (item as? any ScoredVotable)?.score
        return VotingState(
            isUpvoted: isUpvoted,
            score: score.map { isUpvoted && !item.upvoted ? $0 + 1 : $0 },
            canVote: item.voteLinks?.upvote != nil && !isUpvoted,
            canUnvote: isUpvoted,
            isVoting: false
        )
    }

    func upvote(post: Post) async throws {
        await simulateVoteLatency()
        lock.withLock { _ = upvotedIDs.insert(post.id) }
    }

    func upvote(comment: Comment, for post: Post) async throws {
        await simulateVoteLatency()
        lock.withLock { _ = upvotedIDs.insert(comment.id) }
    }

    func unvote(post: Post) async throws {
        await simulateVoteLatency()
        lock.withLock { _ = upvotedIDs.remove(post.id) }
    }

    func unvote(comment: Comment, for post: Post) async throws {
        await simulateVoteLatency()
        lock.withLock { _ = upvotedIDs.remove(comment.id) }
    }

    func upvote(item: any Votable) async throws {
        lock.withLock { _ = upvotedIDs.insert(item.id) }
    }

    func unvote(item: any Votable) async throws {
        lock.withLock { _ = upvotedIDs.remove(item.id) }
    }

    func upvoteComment(_ comment: Comment, for post: Post) async throws {
        try await upvote(comment: comment, for: post)
    }

    func unvoteComment(_ comment: Comment, for post: Post) async throws {
        try await unvote(comment: comment, for: post)
    }
}

struct UITestWhatsNewUseCase: WhatsNewUseCase {
    func shouldShowWhatsNew(currentVersion: String, forceShow: Bool) -> Bool {
        forceShow
    }

    func markWhatsNewShown(for version: String) {}
}

struct UITestSupportUseCase: SupportUseCase {
    func availableProducts() async throws -> [SupportProduct] {
        []
    }

    func purchase(productId: String) async throws -> SupportPurchaseResult {
        .userCancelled
    }

    func restorePurchases() async throws -> SupportPurchaseResult {
        .userCancelled
    }

    func hasActiveSubscription(productId: String) async -> Bool {
        false
    }
}
#endif
