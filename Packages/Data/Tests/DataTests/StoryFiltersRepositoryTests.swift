//
//  StoryFiltersRepositoryTests.swift
//  DataTests
//

@testable import Data
import Domain
import Foundation
import Testing

@Suite("StoryFiltersRepository")
struct StoryFiltersRepositoryTests {
    @Test("Adds and removes phrases and domains in iCloud store")
    func addsAndRemovesFilters() async throws {
        let store = MockUbiquitousKeyValueStore()
        let repository = StoryFiltersRepository(store: store)

        #expect(await repository.filters() == .empty)

        let afterPhrase = try await repository.addPhrase("  is   hiring ")
        #expect(afterPhrase.phrases == ["is hiring"])
        #expect(afterPhrase.domains.isEmpty)

        let afterDomain = try await repository.addDomain("https://www.Example.com/article")
        #expect(afterDomain.phrases == ["is hiring"])
        #expect(afterDomain.domains == ["example.com"])

        // Reloading from a fresh repository reading the same store restores persisted rules.
        let reloadedRepository = StoryFiltersRepository(store: store)
        #expect(await reloadedRepository.filters() == StoryFilters(phrases: ["is hiring"], domains: ["example.com"]))

        let afterRemovePhrase = try await repository.removePhrase("IS HIRING")
        #expect(afterRemovePhrase.phrases.isEmpty)
        #expect(afterRemovePhrase.domains == ["example.com"])

        let afterRemoveDomain = try await repository.removeDomain("www.example.com")
        #expect(afterRemoveDomain == .empty)
    }

    @Test("Malformed stored bytes are preserved and mutations fail closed")
    func malformedBytesArePreserved() async throws {
        let store = MockUbiquitousKeyValueStore()
        let corrupt = Data([0xDE, 0xAD, 0xBE, 0xEF])
        store.set(corrupt, forKey: "StoryFilters.rules")
        let repository = StoryFiltersRepository(store: store)

        #expect(await repository.filters() == .empty)

        await #expect(throws: Error.self) {
            _ = try await repository.addPhrase("crypto")
        }
        await #expect(throws: Error.self) {
            _ = try await repository.addDomain("example.com")
        }

        #expect(store.data(forKey: "StoryFilters.rules") == corrupt)
    }

    @Test("Mutations merge the latest external iCloud snapshot")
    func mutationsMergeExternalState() async throws {
        let store = MockUbiquitousKeyValueStore()
        let localRepo = StoryFiltersRepository(store: store)
        let remoteRepo = StoryFiltersRepository(store: store)

        _ = try await localRepo.addPhrase("is hiring")
        _ = try await remoteRepo.addDomain("example.com")
        _ = try await localRepo.addPhrase("crypto")

        let filters = await localRepo.filters()
        #expect(filters == StoryFilters(phrases: ["is hiring", "crypto"], domains: ["example.com"]))
    }

    @Test("Invalid or duplicate inputs are no-ops without corrupting stored state")
    func invalidAndDuplicateInputsAreNoOps() async throws {
        let store = MockUbiquitousKeyValueStore()
        let repository = StoryFiltersRepository(store: store)

        _ = try await repository.addPhrase("AI")
        let writesBefore = store.setCount

        let dupPhrase = try await repository.addPhrase("ai")
        let blankPhrase = try await repository.addPhrase("   ")
        let invalidDomain = try await repository.addDomain("not a domain")

        #expect(dupPhrase.phrases == ["AI"])
        #expect(blankPhrase.phrases == ["AI"])
        #expect(invalidDomain.domains.isEmpty)
        #expect(store.setCount == writesBefore)
    }

    @Test("WidgetStoryFilters saves, loads, and falls back to empty when missing or corrupt")
    func widgetStoryFiltersRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("widget-story-filters.json")
        #expect(WidgetStoryFilters.load(from: fileURL) == .empty)

        let expected = StoryFilters(phrases: ["is hiring"], domains: ["example.com"])
        #expect(WidgetStoryFilters.save(expected, to: fileURL))
        #expect(WidgetStoryFilters.load(from: fileURL) == expected)

        // Saving empty filters clears prior rules for the widget.
        #expect(WidgetStoryFilters.save(.empty, to: fileURL))
        #expect(WidgetStoryFilters.load(from: fileURL) == .empty)

        // Corrupt file falls back cleanly to empty.
        try Data([0x00, 0xFF]).write(to: fileURL)
        #expect(WidgetStoryFilters.load(from: fileURL) == .empty)
    }

    @Test("WidgetSnapshot filters matching stories and backfills up to limit")
    func widgetSnapshotAppliesStoryFiltersAndBackfills() {
        let posts = [
            makePost(id: 1, title: "Acme is hiring iOS engineers", url: "https://acme.com/jobs"),
            makePost(id: 2, title: "Hidden domain post", url: "https://blog.example.com/post"),
            makePost(id: 3, title: "Allowed similar domain", url: "https://notexample.com/post"),
            makePost(id: 4, title: "He said hello", url: "https://swift.org/news"),
            makePost(id: 5, title: "AI in production", url: "https://tech.org/ai"),
            makePost(id: 6, title: "SQLite internals", url: "https://sqlite.org/internals"),
            makePost(id: 7, title: "Compiler notes", url: "https://compiler.dev/notes")
        ]
        let snapshot = WidgetSnapshot(posts: posts)
        let filters = StoryFilters(phrases: ["is hiring", "AI"], domains: ["example.com"])

        let visible = snapshot.visibleStories(applying: filters, limit: 4)
        #expect(visible.map(\.id) == [3, 4, 6, 7])

        // Removing filters restores all stories from the cached raw snapshot.
        let unfiltered = snapshot.visibleStories(applying: .empty, limit: 4)
        #expect(unfiltered.map(\.id) == [1, 2, 3, 4])
    }

    private func makePost(id: Int, title: String, url: String) -> Post {
        Post(
            id: id,
            url: URL(string: url)!,
            title: title,
            age: "1h",
            commentsCount: 5,
            by: "author",
            score: 42,
            postType: .news,
            upvoted: false
        )
    }
}

private final class MockUbiquitousKeyValueStore: UbiquitousKeyValueStoreProtocol, @unchecked Sendable {
    private var storage: [String: Any] = [:]
    private(set) var setCount = 0

    func data(forKey defaultName: String) -> Data? {
        storage[defaultName] as? Data
    }

    func set(_ value: Any?, forKey defaultName: String) {
        storage[defaultName] = value
        setCount += 1
    }

    func synchronize() -> Bool { true }
}
