//
//  HistoryRepository.swift
//  Data
//
//  Provides an iCloud-synchronised implementation of browsing history.
//

import Domain
import Foundation

public actor HistoryRepository: HistoryUseCase {
    private enum Constants {
        static let historyKey = "History.posts"
        static let maximumEntries = 500
    }

    private let store: UbiquitousKeyValueStoreProtocol
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let now: @Sendable () -> Date
    private var cachedEntries: [HistoryRecord] = []
    private var hasLoadedCache = false
    private var cacheIsCorrupt = false
    private var cachedData: Data?

    public init(
        store: UbiquitousKeyValueStoreProtocol = NSUbiquitousKeyValueStore.default,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.store = store
        self.now = now

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func historyItems() async -> [HistoryItem] {
        refreshCacheFromStore()
        return cachedEntries.map { record in
            HistoryItem(post: record.makePost(), openedAt: record.openedAt)
        }
    }

    public func recordVisit(post: Post) async {
        refreshCacheFromStore()
        // Preserve malformed stored bytes and the last valid snapshot rather than
        // replacing recoverable history or credentials with a new local write.
        guard !cacheIsCorrupt else { return }

        let openedAt = now()
        var updatedEntries = cachedEntries
        updatedEntries.removeAll { $0.id == post.id }

        let entry = HistoryRecord(post: post, openedAt: openedAt)
        // Reopening at the same timestamp still moves the story to the top.
        let insertionIndex = updatedEntries.firstIndex {
            $0.openedAt.timeIntervalSinceReferenceDate <= openedAt.timeIntervalSinceReferenceDate
        } ?? updatedEntries.endIndex
        updatedEntries.insert(entry, at: insertionIndex)

        if updatedEntries.count > Constants.maximumEntries {
            updatedEntries.removeLast(updatedEntries.count - Constants.maximumEntries)
        }
        persist(updatedEntries)
    }

    public func removeHistory(id: Int) async {
        refreshCacheFromStore()
        guard !cacheIsCorrupt else { return }

        let updatedEntries = cachedEntries.filter { $0.id != id }
        guard updatedEntries.count != cachedEntries.count else { return }
        persist(updatedEntries)
    }

    public func clearHistory() async {
        refreshCacheFromStore()
        guard !cacheIsCorrupt else { return }
        persist([])
    }
}

private extension HistoryRepository {
    func refreshCacheFromStore() {
        _ = store.synchronize()
        let data = store.data(forKey: Constants.historyKey)
        // Reuse decoded entries only while the actual store bytes are unchanged.
        guard !hasLoadedCache || data != cachedData else { return }
        cachedData = data
        guard let data else {
            cachedEntries = []
            hasLoadedCache = true
            cacheIsCorrupt = false
            return
        }

        guard let entries = try? decoder.decode([HistoryRecord].self, from: data) else {
            // Preserve any last-known-good snapshot and refuse writes until a valid
            // external payload arrives.
            hasLoadedCache = true
            cacheIsCorrupt = true
            return
        }

        cachedEntries = normalized(entries)
        hasLoadedCache = true
        cacheIsCorrupt = false
    }

    func normalized(_ entries: [HistoryRecord]) -> [HistoryRecord] {
        let ordered = entries.enumerated().sorted { lhs, rhs in
            let lhsTime = lhs.element.openedAt.timeIntervalSinceReferenceDate
            let rhsTime = rhs.element.openedAt.timeIntervalSinceReferenceDate
            if lhsTime == rhsTime {
                return lhs.offset < rhs.offset
            }
            return lhsTime > rhsTime
        }

        var seenIDs = Set<Int>()
        var result: [HistoryRecord] = []
        result.reserveCapacity(min(entries.count, Constants.maximumEntries))
        for (_, entry) in ordered where seenIDs.insert(entry.id).inserted {
            result.append(entry)
            if result.count == Constants.maximumEntries { break }
        }
        return result
    }

    func persist(_ entries: [HistoryRecord]) {
        guard let data = try? encoder.encode(entries) else { return }
        store.set(data, forKey: Constants.historyKey)
        cachedEntries = entries
        cachedData = data
        hasLoadedCache = true
        cacheIsCorrupt = false
        _ = store.synchronize()
    }
}

private struct HistoryRecord: Codable, Sendable {
    let id: Int
    let url: URL
    let title: String
    let age: String
    let commentsCount: Int
    let by: String
    let score: Int
    let postTypeRawValue: String
    let openedAt: Date

    init(post: Post, openedAt: Date) {
        id = post.id
        url = post.url
        title = post.title
        age = post.age
        commentsCount = post.commentsCount
        by = post.by
        score = post.score
        postTypeRawValue = post.postType.rawValue
        self.openedAt = openedAt
    }

    func makePost() -> Post {
        let postType = PostType(rawValue: postTypeRawValue) ?? .news
        return Post(
            id: id,
            url: url,
            title: title,
            age: age,
            commentsCount: commentsCount,
            by: by,
            score: score,
            postType: postType,
            upvoted: false,
            isBookmarked: false,
            isRead: true,
            voteLinks: nil,
            text: nil,
            comments: nil
        )
    }
}
