//
//  HistoryController.swift
//  Shared
//
//  Centralises browsing history state and external store refreshes.
//

import Domain
import Foundation

@MainActor
public final class HistoryController {
    private let historyUseCase: any HistoryUseCase
    private let notificationCenter: NotificationCenter
    private var cachedItems: [HistoryItem] = []
    private var mutationGeneration = 0
    private var activeMutationCount = 0
    private var externalChangesObserver: NSObjectProtocol?
    private var externalRefreshTask: Task<Void, Never>?
    private var externalRefreshPending = false

    public init(
        historyUseCase: any HistoryUseCase = DependencyContainer.shared.getHistoryUseCase(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.historyUseCase = historyUseCase
        self.notificationCenter = notificationCenter
        externalChangesObserver = notificationCenter.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.scheduleExternalRefresh()
            }
        }
    }

    isolated deinit {
        externalRefreshTask?.cancel()
        if let externalChangesObserver {
            notificationCenter.removeObserver(externalChangesObserver)
        }
    }

    @discardableResult
    public func refreshHistory() async -> [HistoryItem] {
        let generation = mutationGeneration
        let items = await historyUseCase.historyItems()
        guard generation == mutationGeneration, activeMutationCount == 0 else {
            return cachedItems
        }
        cachedItems = items
        return items
    }

    public func recordVisit(post: Post) async {
        await performMutation { useCase in
            await useCase.recordVisit(post: post)
        }
    }

    public func remove(id: Int) async {
        await performMutation { useCase in
            await useCase.removeHistory(id: id)
        }
    }

    public func clear() async {
        await performMutation { useCase in
            await useCase.clearHistory()
        }
    }

    private func performMutation(_ operation: (any HistoryUseCase) async -> Void) async {
        mutationGeneration += 1
        activeMutationCount += 1
        await operation(historyUseCase)
        activeMutationCount -= 1
        mutationGeneration += 1
        if activeMutationCount == 0, externalRefreshPending {
            scheduleExternalRefresh()
        }
        notificationCenter.post(name: .historyDidChange, object: nil)
    }

    private func scheduleExternalRefresh() {
        externalRefreshPending = true
        guard externalRefreshTask == nil, activeMutationCount == 0 else { return }
        externalRefreshPending = false
        let generation = mutationGeneration
        let useCase = historyUseCase
        externalRefreshTask = Task { @MainActor [weak self, useCase] in
            let items = await useCase.historyItems()
            guard !Task.isCancelled else { return }
            self?.completeExternalRefresh(items: items, generation: generation)
        }
    }

    private func completeExternalRefresh(items: [HistoryItem], generation: Int) {
        externalRefreshTask = nil
        if generation != mutationGeneration || activeMutationCount > 0 {
            externalRefreshPending = true
        } else {
            if items != cachedItems {
                cachedItems = items
                notificationCenter.post(name: .historyDidChange, object: nil)
            }
        }
        if externalRefreshPending { scheduleExternalRefresh() }
    }
}
