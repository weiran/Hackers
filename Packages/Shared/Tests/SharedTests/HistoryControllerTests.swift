//
//  HistoryControllerTests.swift
//  SharedTests
//

@testable import Shared
import Domain
import Foundation
import Testing

@Suite("HistoryController", .serialized)
@MainActor
struct HistoryControllerTests {
    @Test("Refreshing returns history items and record notifies observers")
    func refreshAndRecordNotify() async {
        let useCase = StubHistoryUseCase()
        let controller = HistoryController(historyUseCase: useCase)
        let notifications = MainActorHistoryNotificationRecorder()
        let observer = NotificationCenter.default.addObserver(
            forName: .historyDidChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { notifications.record() }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        await useCase.seed([
            HistoryItem(post: makeHistoryPost(id: 1), openedAt: Date(timeIntervalSince1970: 1))
        ])
        let initial = await controller.refreshHistory()
        #expect(initial.map(\.post.id) == [1])

        await controller.recordVisit(post: makeHistoryPost(id: 2))
        await notifications.waitForCount(1)
        let updated = await controller.refreshHistory()
        #expect(updated.map(\.post.id) == [2, 1])
    }

    @Test("Remove and clear mutate the underlying store and notify")
    func removeAndClear() async {
        let useCase = StubHistoryUseCase()
        let controller = HistoryController(historyUseCase: useCase)
        await useCase.seed([
            HistoryItem(post: makeHistoryPost(id: 1), openedAt: Date(timeIntervalSince1970: 2)),
            HistoryItem(post: makeHistoryPost(id: 2), openedAt: Date(timeIntervalSince1970: 1))
        ])

        await controller.remove(id: 1)
        #expect(await controller.refreshHistory().map(\.post.id) == [2])

        await controller.clear()
        #expect(await controller.refreshHistory().isEmpty)
    }

    @Test("External store changes refresh and notify only when history changes")
    func externalChangesNotifyOnlyOnChange() async {
        let useCase = MutableHistoryUseCase()
        let notificationCenter = NotificationCenter()
        let controller = HistoryController(historyUseCase: useCase, notificationCenter: notificationCenter)
        _ = await controller.refreshHistory()

        let notifications = MainActorHistoryNotificationRecorder()
        let observer = notificationCenter.addObserver(
            forName: .historyDidChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { notifications.record() }
        }
        defer { notificationCenter.removeObserver(observer) }

        await useCase.setItems([
            HistoryItem(post: makeHistoryPost(id: 1), openedAt: Date(timeIntervalSince1970: 1))
        ])
        notificationCenter.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        await useCase.waitUntilReadCount(2)
        await notifications.waitForCount(1)
        let changedReadCount = await useCase.currentReadCount()
        #expect(changedReadCount == 2)

        notificationCenter.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        await useCase.waitUntilReadCount(3)
        let unchangedReadCount = await useCase.currentReadCount()
        #expect(unchangedReadCount == 3)
        #expect(notifications.count == 1)
    }

    @Test("A stale refresh cannot replace history after a local record")
    func staleRefreshCannotOverwriteLocalRecord() async {
        let useCase = GatedHistoryUseCase()
        let controller = HistoryController(historyUseCase: useCase)
        await useCase.seed([
            HistoryItem(post: makeHistoryPost(id: 1), openedAt: Date(timeIntervalSince1970: 1))
        ])
        await useCase.enableGating()

        let refreshTask = Task { await controller.refreshHistory() }
        await useCase.waitUntilRefreshStarted()

        await controller.recordVisit(post: makeHistoryPost(id: 2))

        await useCase.releaseRefresh()
        _ = await refreshTask.value
        let snapshot = await controller.refreshHistory()
        #expect(snapshot.map(\.post.id) == [2, 1])
    }

    @Test("A suspended external read does not retain the controller")
    func externalReadDoesNotRetainController() async {
        let useCase = GatedHistoryUseCase()
        let center = NotificationCenter()
        var controller: HistoryController? = HistoryController(
            historyUseCase: useCase, notificationCenter: center
        )
        _ = await controller?.refreshHistory()
        await useCase.enableGating()
        center.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        await useCase.waitUntilReadCount(2)
        weak var releasedController = controller
        controller = nil
        #expect(releasedController == nil)
        await useCase.releaseRefresh()
    }
}

private func makeHistoryPost(id: Int) -> Post {
    Post(
        id: id,
        url: URL(string: "https://example.com/\(id)")!,
        title: "Post \(id)",
        age: "1h",
        commentsCount: 0,
        by: "user",
        score: 1,
        postType: .news,
        upvoted: false
    )
}

private actor StubHistoryUseCase: HistoryUseCase {
    private var items: [HistoryItem] = []

    func historyItems() async -> [HistoryItem] {
        items
    }

    func recordVisit(post: Post) async {
        items.removeAll { $0.post.id == post.id }
        items.insert(HistoryItem(post: post, openedAt: Date()), at: 0)
    }

    func removeHistory(id: Int) async {
        items.removeAll { $0.post.id == id }
    }

    func clearHistory() async {
        items.removeAll()
    }

    func seed(_ items: [HistoryItem]) {
        self.items = items
    }
}

private actor MutableHistoryUseCase: HistoryUseCase {
    private var items: [HistoryItem] = []
    private var readCount = 0
    private var readWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func historyItems() async -> [HistoryItem] {
        readCount += 1
        let waiters = readWaiters.filter { readCount >= $0.target }
        readWaiters.removeAll { readCount >= $0.target }
        waiters.forEach { $0.continuation.resume() }
        return items
    }

    func recordVisit(post: Post) async {
        items.removeAll { $0.post.id == post.id }
        items.insert(HistoryItem(post: post, openedAt: Date()), at: 0)
    }

    func removeHistory(id: Int) async {
        items.removeAll { $0.post.id == id }
    }

    func clearHistory() async {
        items.removeAll()
    }

    func setItems(_ items: [HistoryItem]) {
        self.items = items
    }

    func currentReadCount() -> Int { readCount }

    func waitUntilReadCount(_ target: Int) async {
        if readCount >= target { return }
        await withCheckedContinuation { continuation in
            readWaiters.append((target, continuation))
        }
    }
}

private actor GatedHistoryUseCase: HistoryUseCase {
    private var items: [HistoryItem] = []
    private var gated = false
    private var hasPendingRefresh = false
    private var readCount = 0
    private var readWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var refreshStarted = false
    private var refreshWaiter: CheckedContinuation<Void, Never>?
    private var pendingRefresh: (snapshot: [HistoryItem], continuation: CheckedContinuation<[HistoryItem], Never>)?

    func historyItems() async -> [HistoryItem] {
        readCount += 1
        let waiters = readWaiters.filter { readCount >= $0.target }
        readWaiters.removeAll { readCount >= $0.target }
        waiters.forEach { $0.continuation.resume() }
        guard gated, !hasPendingRefresh else { return items }
        hasPendingRefresh = true
        refreshStarted = true
        refreshWaiter?.resume()
        refreshWaiter = nil
        let snapshot = items
        return await withCheckedContinuation { continuation in
            pendingRefresh = (snapshot, continuation)
        }
    }

    func recordVisit(post: Post) async {
        items.removeAll { $0.post.id == post.id }
        items.insert(HistoryItem(post: post, openedAt: Date()), at: 0)
    }

    func removeHistory(id: Int) async {
        items.removeAll { $0.post.id == id }
    }

    func clearHistory() async {
        items.removeAll()
    }

    func seed(_ items: [HistoryItem]) {
        self.items = items
    }

    func enableGating() {
        gated = true
    }

    func waitUntilRefreshStarted() async {
        if refreshStarted { return }
        await withCheckedContinuation { continuation in
            refreshWaiter = continuation
        }
    }

    func waitUntilReadCount(_ target: Int) async {
        if readCount >= target { return }
        await withCheckedContinuation { continuation in
            readWaiters.append((target, continuation))
        }
    }

    func releaseRefresh() {
        gated = false
        hasPendingRefresh = false
        let pending = pendingRefresh
        pendingRefresh = nil
        pending?.continuation.resume(returning: pending?.snapshot ?? [])
    }
}

@MainActor
private final class MainActorHistoryNotificationRecorder {
    private(set) var count = 0
    private var waiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func record() {
        count += 1
        let ready = waiters.filter { count >= $0.target }
        waiters.removeAll { count >= $0.target }
        ready.forEach { $0.continuation.resume() }
    }

    func waitForCount(_ target: Int) async {
        if count >= target { return }
        await withCheckedContinuation { continuation in
            waiters.append((target, continuation))
        }
    }
}
