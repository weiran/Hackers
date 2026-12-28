//
//  HistoryRepositoryTests.swift
//  DataTests
//

@testable import Data
import Domain
import Foundation
import Testing

@Suite("HistoryRepository")
struct HistoryRepositoryTests {
    private let historyKey = "History.posts"
    private let readStatusKey = "ReadStatus.posts"
    private let bookmarksKey = "Bookmarks.posts"

    @Test("Recording visits stores metadata and orders newest first")
    func recordsMetadataNewestFirst() async throws {
        let store = MockHistoryStore()
        let clock = HistoryTestClock(Date(timeIntervalSince1970: 1_000))
        let repository = HistoryRepository(store: store, now: { clock.now })

        let first = makePost(id: 1, title: "First Post")
        let second = makePost(id: 2, title: "Second Post")
        await repository.recordVisit(post: first)
        clock.set(Date(timeIntervalSince1970: 2_000))
        await repository.recordVisit(post: second)

        let items = await repository.historyItems()
        #expect(items.map(\.post.id) == [2, 1])
        #expect(items.map(\.openedAt) == [Date(timeIntervalSince1970: 2_000), Date(timeIntervalSince1970: 1_000)])

        let latest = try #require(items.first)
        #expect(latest.post.title == second.title)
        #expect(latest.post.url == second.url)
        #expect(latest.post.age == second.age)
        #expect(latest.post.commentsCount == second.commentsCount)
        #expect(latest.post.by == second.by)
        #expect(latest.post.score == second.score)
        #expect(latest.post.isRead)
    }

    @Test("Reopening a story moves it to the top without duplicating it")
    func reopeningMovesToTopAndDeduplicates() async {
        let store = MockHistoryStore()
        let clock = HistoryTestClock(Date(timeIntervalSince1970: 1))
        let repository = HistoryRepository(store: store, now: { clock.next() })

        await repository.recordVisit(post: makePost(id: 1))
        await repository.recordVisit(post: makePost(id: 2))
        await repository.recordVisit(post: makePost(id: 3))
        await repository.recordVisit(post: makePost(id: 1))

        let items = await repository.historyItems()
        #expect(items.map(\.post.id) == [1, 3, 2])
    }

    @Test("Equal timestamps preserve reopening order across reloads")
    func equalTimestampsMoveReopenedStoryToTop() async {
        let store = MockHistoryStore()
        let fixedTime = Date(timeIntervalSince1970: 5_000)
        let repository = HistoryRepository(store: store, now: { fixedTime })

        await repository.recordVisit(post: makePost(id: 1))
        await repository.recordVisit(post: makePost(id: 2))
        await repository.recordVisit(post: makePost(id: 1))

        #expect(await repository.historyItems().map(\.post.id) == [1, 2])
        #expect(await repository.historyItems().count == 2)

        let reloaded = HistoryRepository(store: store)
        #expect(await reloaded.historyItems().map(\.post.id) == [1, 2])
    }

    @Test("History persists across repository instances")
    func persistsAcrossInstances() async {
        let store = MockHistoryStore()
        let repository = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 10) })
        let post = makePost(id: 42, title: "Persisted Story")
        await repository.recordVisit(post: post)

        let reloaded = HistoryRepository(store: store)
        let items = await reloaded.historyItems()
        #expect(items.count == 1)
        #expect(items.first?.post.id == 42)
        #expect(items.first?.post.title == "Persisted Story")
        #expect(items.first?.openedAt == Date(timeIntervalSince1970: 10))
    }

    @Test("History is capped at 500 stories, dropping the oldest")
    func capsAt500Stories() async {
        let store = MockHistoryStore()
        let clock = HistoryTestClock(Date(timeIntervalSince1970: 1))
        let repository = HistoryRepository(store: store, now: { clock.next() })

        for id in 0 ... 500 {
            await repository.recordVisit(post: makePost(id: id))
        }

        let items = await repository.historyItems()
        #expect(items.count == 500)
        #expect(items.first?.post.id == 500)
        #expect(items.last?.post.id == 1)
        #expect(!items.map(\.post.id).contains(0))
    }

    @Test("History omits post bodies and vote credentials")
    func omitsPostBodiesAndVoteCredentials() async throws {
        let store = MockHistoryStore()
        let repository = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 100) })
        let postWithSecrets = Post(
            id: 77,
            url: URL(string: "https://example.com/77")!,
            title: "Secret Story",
            age: "1 hour ago",
            commentsCount: 12,
            by: "tester",
            score: 88,
            postType: .news,
            upvoted: false,
            voteLinks: VoteLinks(
                upvote: URL(string: "https://news.ycombinator.com/vote?id=77&how=up&auth=SECRET_TOKEN&goto=news"),
                unvote: URL(string: "https://news.ycombinator.com/vote?id=77&how=un&auth=SECRET_TOKEN&goto=news")
            ),
            text: "<p>Full post body that must not be stored</p>"
        )

        await repository.recordVisit(post: postWithSecrets)

        let storedData = try #require(store.data(forKey: historyKey))
        let storedJSON = try #require(String(data: storedData, encoding: .utf8))
        #expect(!storedJSON.contains("Full post body"))
        #expect(!storedJSON.contains("\"text\""))
        #expect(!storedJSON.contains("voteLinks"))
        #expect(!storedJSON.contains("SECRET_TOKEN"))

        let item = try #require(await repository.historyItems().first)
        #expect(item.post.text == nil)
        #expect(item.post.voteLinks == nil)
        #expect(item.post.comments == nil)
    }

    @Test("A full 500-story history stays within a compact share of the key-value budget")
    func fullHistoryPayloadIsCompact() async throws {
        let store = MockHistoryStore()
        let clock = HistoryTestClock(Date(timeIntervalSince1970: 1))
        let repository = HistoryRepository(store: store, now: { clock.next() })
        let title = String(repeating: "Long story title ", count: 8)
        let url = URL(string: "https://example.com/" + String(repeating: "path/", count: 32))!

        for id in 0 ..< 500 {
            let post = Post(
                id: id,
                url: url,
                title: title,
                age: "21 hours ago",
                commentsCount: 1_234,
                by: "commenter",
                score: 987,
                postType: .news,
                upvoted: false,
                text: String(repeating: "body text ", count: 200)
            )
            await repository.recordVisit(post: post)
        }

        let data = try #require(store.data(forKey: historyKey))
        #expect(data.count < 500_000)
    }

    @Test("Removing a story leaves the other entries and other stores untouched")
    func removesSingleStory() async {
        let store = MockHistoryStore()
        let clock = HistoryTestClock(Date(timeIntervalSince1970: 1))
        let history = HistoryRepository(store: store, now: { clock.next() })
        await history.recordVisit(post: makePost(id: 1))
        await history.recordVisit(post: makePost(id: 2))
        await history.recordVisit(post: makePost(id: 2))

        await history.removeHistory(id: 2)

        #expect(await history.historyItems().map(\.post.id) == [1])
        let reloaded = HistoryRepository(store: store)
        #expect(await reloaded.historyItems().map(\.post.id) == [1])

        await reloaded.recordVisit(post: makePost(id: 1))
        await reloaded.recordVisit(post: makePost(id: 2))
        await reloaded.removeHistory(id: 1)
        #expect(await reloaded.historyItems().map(\.post.id) == [2])
    }

    @Test("Removing an absent story does not change stored history")
    func removingAbsentStoryIsNoOp() async throws {
        let store = MockHistoryStore()
        let repository = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        await repository.recordVisit(post: makePost(id: 1))
        let before = try #require(store.data(forKey: historyKey))

        await repository.removeHistory(id: 999)

        #expect(store.data(forKey: historyKey) == before)
        #expect(await repository.historyItems().map(\.post.id) == [1])
    }

    @Test("Clearing history preserves read state and bookmarks")
    func clearPreservesReadStateAndBookmarks() async {
        let store = MockHistoryStore()
        let bookmarks = BookmarksRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        let readStatus = ReadStatusRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        let history = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        let post = makePost(id: 7)

        _ = try? await bookmarks.toggleBookmark(post: post)
        await readStatus.markPostRead(id: post.id)
        await history.recordVisit(post: post)

        await history.clearHistory()

        #expect(await history.historyItems().isEmpty)
        #expect(await readStatus.readPostIDs() == [post.id])
        #expect(await bookmarks.bookmarkedIDs() == [post.id])
        #expect(store.data(forKey: readStatusKey) != nil)
        #expect(store.data(forKey: bookmarksKey) != nil)
    }

    @Test("History does not backfill from existing read IDs")
    func doesNotBackfillFromReadStatus() async {
        let store = MockHistoryStore()
        let readStatus = ReadStatusRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        await readStatus.markPostRead(id: 42)
        await readStatus.markPostRead(id: 43)

        let history = HistoryRepository(store: store)
        #expect(await history.historyItems().isEmpty)
        #expect(store.data(forKey: historyKey) == nil)
    }

    @Test("History merges external updates before recording local visits")
    func mergesExternalUpdates() async {
        let store = MockHistoryStore()
        let localClock = HistoryTestClock(Date(timeIntervalSince1970: 1))
        let local = HistoryRepository(store: store, now: { localClock.now })
        let external = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 2) })

        await local.recordVisit(post: makePost(id: 1))
        await external.recordVisit(post: makePost(id: 2))
        localClock.set(Date(timeIntervalSince1970: 3))
        await local.recordVisit(post: makePost(id: 3))

        #expect(await local.historyItems().map(\.post.id) == [3, 2, 1])
    }

    @Test("Malformed history bytes are preserved and block writes")
    func malformedHistoryIsPreserved() async {
        let store = MockHistoryStore()
        let corrupt = Data([0xde, 0xad, 0xbe, 0xef])
        store.set(corrupt, forKey: historyKey)
        let repository = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 1) })

        #expect(await repository.historyItems().isEmpty)
        await repository.recordVisit(post: makePost(id: 1))
        #expect(store.data(forKey: historyKey) == corrupt)

        await repository.removeHistory(id: 1)
        #expect(store.data(forKey: historyKey) == corrupt)

        await repository.clearHistory()
        #expect(store.data(forKey: historyKey) == corrupt)
    }

    @Test("Corruption arriving after a valid cache keeps the last valid snapshot until replaced")
    func corruptionAfterValidCacheKeepsSnapshot() async {
        let store = MockHistoryStore()
        let repository = HistoryRepository(store: store, now: { Date(timeIntervalSince1970: 1) })
        await repository.recordVisit(post: makePost(id: 1))
        #expect(await repository.historyItems().map(\.post.id) == [1])

        let corrupt = Data([0xba, 0xad])
        store.set(corrupt, forKey: historyKey)
        await repository.recordVisit(post: makePost(id: 2))
        #expect(store.data(forKey: historyKey) == corrupt)
        #expect(await repository.historyItems().map(\.post.id) == [1])

        let validPayload = try? JSONSerialization.data(withJSONObject: [
            ["id": 9, "url": "https://example.com/9", "title": "Recovered", "age": "now",
             "commentsCount": 0, "by": "tester", "score": 1, "postTypeRawValue": "news",
             "openedAt": "1970-01-01T00:00:01Z"]
        ])
        store.set(validPayload, forKey: historyKey)
        await repository.recordVisit(post: makePost(id: 3))
        #expect(await repository.historyItems().map(\.post.id) == [3, 9])
    }

    @Test("Stored duplicates and overflow are normalized on read")
    func normalizesStoredPayload() async throws {
        let store = MockHistoryStore()
        let entries = (0 ... 500).map { index in
            [
                "id": index,
                "url": "https://example.com/\(index)",
                "title": "Story \(index)",
                "age": "1h",
                "commentsCount": 1,
                "by": "user",
                "score": 1,
                "postTypeRawValue": "news",
                "openedAt": ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(1_000 + 505 - index)))
            ] as [String: Any]
        } + [[
            "id": 0,
            "url": "https://example.com/0",
            "title": "Older duplicate",
            "age": "1h",
            "commentsCount": 1,
            "by": "user",
            "score": 1,
            "postTypeRawValue": "news",
            "openedAt": "1970-01-01T00:00:01Z"
        ]]
        let data = try JSONSerialization.data(withJSONObject: entries)
        store.set(data, forKey: historyKey)

        let repository = HistoryRepository(store: store)
        let items = await repository.historyItems()
        #expect(items.count == 500)
        #expect(Set(items.map(\.post.id)).count == 500)
        #expect(items.first?.post.id == 0)
        #expect(items.first?.post.title == "Story 0")
        #expect(items.last?.post.id == 499)
    }
}

private func makePost(id: Int, title: String? = nil) -> Post {
    Post(
        id: id,
        url: URL(string: "https://example.com/\(id)")!,
        title: title ?? "Story \(id)",
        age: "1 hour ago",
        commentsCount: id + 10,
        by: "user\(id)",
        score: id + 100,
        postType: .news,
        upvoted: false
    )
}

private final class HistoryTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var now: Date {
        lock.withLock { current }
    }

    func set(_ date: Date) {
        lock.withLock { current = date }
    }

    func next() -> Date {
        lock.withLock {
            let value = current
            current = current.addingTimeInterval(1)
            return value
        }
    }
}

private final class MockHistoryStore: UbiquitousKeyValueStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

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

    func synchronize() -> Bool { true }
}
