//
//  StoryFiltersControllerTests.swift
//  SharedTests
//

@testable import Shared
import Domain
import Foundation
import Testing

@Suite("StoryFiltersController", .serialized)
@MainActor
struct StoryFiltersControllerTests {
    @Test("Refresh loads filters from use case and matches posts")
    func refreshLoadsFilters() async {
        let useCase = StubStoryFiltersUseCase(
            filters: StoryFilters(phrases: ["is hiring"], domains: ["example.com"])
        )
        let center = NotificationCenter()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: center)

        let loaded = await controller.refreshFilters()
        #expect(loaded == StoryFilters(phrases: ["is hiring"], domains: ["example.com"]))
        #expect(controller.filters == loaded)
        #expect(controller.matches(makePost(title: "Acme is hiring", url: "https://acme.com")))
        #expect(controller.matches(makePost(title: "News", url: "https://blog.example.com/1")))
        #expect(!controller.matches(makePost(title: "News", url: "https://notexample.com/1")))
    }

    @Test("Adding and removing phrases and domains updates cache and notifies on change")
    func mutationsUpdateCacheAndNotify() async throws {
        let useCase = StubStoryFiltersUseCase()
        let center = NotificationCenter()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: center)

        let recorder = MainActorCounter()
        let observer = center.addObserver(forName: .storyFiltersDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { recorder.increment() }
        }
        defer { center.removeObserver(observer) }

        _ = try await controller.addPhrase("is hiring")
        #expect(controller.filters.phrases == ["is hiring"])
        #expect(recorder.count == 1)

        // Duplicate addition does not emit a redundant notification.
        _ = try await controller.addPhrase("IS HIRING")
        #expect(recorder.count == 1)

        _ = try await controller.addDomain("https://www.example.com/post")
        #expect(controller.filters.domains == ["example.com"])
        #expect(recorder.count == 2)

        _ = try await controller.removeDomain("example.com")
        #expect(controller.filters.domains.isEmpty)
        #expect(recorder.count == 3)

        _ = try await controller.removePhrase("is hiring")
        #expect(controller.filters.isEmpty)
        #expect(recorder.count == 4)
    }

    @Test("Stale refresh cannot overwrite a newer local mutation")
    func staleRefreshCannotOverwriteMutation() async throws {
        let useCase = GatedStoryFiltersUseCase()
        let center = NotificationCenter()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: center)

        let refreshTask = Task { await controller.refreshFilters() }
        await useCase.waitUntilRefreshStarted()

        _ = try await controller.addPhrase("crypto")
        #expect(controller.filters.phrases == ["crypto"])

        await useCase.releaseRefresh()
        let staleResult = await refreshTask.value
        #expect(staleResult.phrases == ["crypto"])
        #expect(controller.filters.phrases == ["crypto"])
    }

    @Test("External iCloud changes refresh filters and notify only when changed")
    func externalChangesRefreshAndNotify() async {
        let useCase = MutableStoryFiltersUseCase(filters: StoryFilters(phrases: ["AI"]))
        let center = NotificationCenter()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: center)
        _ = await controller.refreshFilters()

        let recorder = MainActorCounter()
        let observer = center.addObserver(forName: .storyFiltersDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { recorder.increment() }
        }
        defer { center.removeObserver(observer) }

        await useCase.setFilters(StoryFilters(phrases: ["AI"], domains: ["example.com"]))
        center.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        await useCase.waitUntilReadCount(2)
        await recorder.waitForCount(1)
        #expect(controller.filters.domains == ["example.com"])
        #expect(recorder.count == 1)

        // Second notification with identical state does not emit another notification.
        center.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        await useCase.waitUntilReadCount(3)
        #expect(recorder.count == 1)
    }

    @Test("ToastPresenter invokes action once and dismisses immediately")
    func toastActionRunsOnceAndDismisses() {
        let presenter = ToastPresenter()
        var invokedCount = 0
        let action = ToastAction(title: "Undo") {
            invokedCount += 1
        }
        presenter.show(text: "Hid stories from example.com", action: action)
        guard let toastID = presenter.message?.id else {
            Issue.record("Expected active toast message")
            return
        }

        presenter.performAction(for: toastID)
        #expect(invokedCount == 1)
        #expect(presenter.message == nil)

        // A duplicate tap with the same ID is ignored.
        presenter.performAction(for: toastID)
        #expect(invokedCount == 1)
    }

    private func makePost(title: String, url: String) -> Post {
        Post(
            id: 1,
            url: URL(string: url)!,
            title: title,
            age: "1h",
            commentsCount: 0,
            by: "tester",
            score: 1,
            postType: .news,
            upvoted: false
        )
    }
}

private actor StubStoryFiltersUseCase: StoryFiltersUseCase {
    private var current: StoryFilters

    init(filters: StoryFilters = .empty) {
        current = filters
    }

    func filters() async -> StoryFilters { current }

    func addPhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.addingPhrase(phrase)
        return current
    }

    func removePhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.removingPhrase(phrase)
        return current
    }

    func addDomain(_ domain: String) async throws -> StoryFilters {
        current = current.addingDomain(domain)
        return current
    }

    func removeDomain(_ domain: String) async throws -> StoryFilters {
        current = current.removingDomain(domain)
        return current
    }
}

private actor GatedStoryFiltersUseCase: StoryFiltersUseCase {
    private var current: StoryFilters = .empty
    private var refreshStarted = false
    private var hasGated = false
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var pendingRefresh: (snapshot: StoryFilters, continuation: CheckedContinuation<StoryFilters, Never>)?

    func filters() async -> StoryFilters {
        refreshStarted = true
        startWaiter?.resume()
        startWaiter = nil
        guard !hasGated else { return current }
        hasGated = true
        let snapshot = current
        return await withCheckedContinuation { continuation in
            pendingRefresh = (snapshot, continuation)
        }
    }

    func addPhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.addingPhrase(phrase)
        return current
    }

    func removePhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.removingPhrase(phrase)
        return current
    }

    func addDomain(_ domain: String) async throws -> StoryFilters {
        current = current.addingDomain(domain)
        return current
    }

    func removeDomain(_ domain: String) async throws -> StoryFilters {
        current = current.removingDomain(domain)
        return current
    }

    func waitUntilRefreshStarted() async {
        if refreshStarted { return }
        await withCheckedContinuation { startWaiter = $0 }
    }

    func releaseRefresh() {
        let pending = pendingRefresh
        pendingRefresh = nil
        pending?.continuation.resume(returning: pending?.snapshot ?? .empty)
    }
}

private actor MutableStoryFiltersUseCase: StoryFiltersUseCase {
    private var current: StoryFilters
    private var readCount = 0
    private var readWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    init(filters: StoryFilters) {
        current = filters
    }

    func filters() async -> StoryFilters {
        readCount += 1
        let ready = readWaiters.filter { readCount >= $0.target }
        readWaiters.removeAll { readCount >= $0.target }
        ready.forEach { $0.continuation.resume() }
        return current
    }

    func setFilters(_ filters: StoryFilters) {
        current = filters
    }

    func waitUntilReadCount(_ target: Int) async {
        if readCount >= target { return }
        await withCheckedContinuation { readWaiters.append((target, $0)) }
    }

    func addPhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.addingPhrase(phrase)
        return current
    }

    func removePhrase(_ phrase: String) async throws -> StoryFilters {
        current = current.removingPhrase(phrase)
        return current
    }

    func addDomain(_ domain: String) async throws -> StoryFilters {
        current = current.addingDomain(domain)
        return current
    }

    func removeDomain(_ domain: String) async throws -> StoryFilters {
        current = current.removingDomain(domain)
        return current
    }
}

@MainActor
private final class MainActorCounter {
    private(set) var count = 0
    private var waiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func increment() {
        count += 1
        let ready = waiters.filter { count >= $0.target }
        waiters.removeAll { count >= $0.target }
        ready.forEach { $0.continuation.resume() }
    }

    func waitForCount(_ target: Int) async {
        if count >= target { return }
        await withCheckedContinuation { waiters.append((target, $0)) }
    }
}
