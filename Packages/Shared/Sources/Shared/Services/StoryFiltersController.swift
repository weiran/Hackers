//
//  StoryFiltersController.swift
//  Shared
//
//  Centralises synced story filter state across Settings, Feed, and widget publishing.
//

import Domain
import Foundation
import Observation

@MainActor
@Observable
public final class StoryFiltersController {
    public private(set) var filters: StoryFilters = .empty

    @ObservationIgnored private let storyFiltersUseCase: any StoryFiltersUseCase
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private var mutationGeneration = 0
    @ObservationIgnored private var activeMutationCount = 0
    @ObservationIgnored private var externalChangesObserver: NSObjectProtocol?
    @ObservationIgnored private var externalRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var externalRefreshPending = false

    public init(
        storyFiltersUseCase: any StoryFiltersUseCase = DependencyContainer.shared.getStoryFiltersUseCase(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.storyFiltersUseCase = storyFiltersUseCase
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
    public func refreshFilters() async -> StoryFilters {
        let generation = mutationGeneration
        let loaded = await storyFiltersUseCase.filters()
        guard generation == mutationGeneration, activeMutationCount == 0 else { return filters }
        let changed = loaded != filters
        filters = loaded
        if changed {
            notificationCenter.post(name: .storyFiltersDidChange, object: nil)
        }
        return loaded
    }

    public func matches(_ post: Post) -> Bool {
        filters.matches(post)
    }

    @discardableResult
    public func addPhrase(_ phrase: String) async throws -> StoryFilters {
        try await performMutation { try await storyFiltersUseCase.addPhrase(phrase) }
    }

    @discardableResult
    public func removePhrase(_ phrase: String) async throws -> StoryFilters {
        try await performMutation { try await storyFiltersUseCase.removePhrase(phrase) }
    }

    @discardableResult
    public func addDomain(_ domain: String) async throws -> StoryFilters {
        try await performMutation { try await storyFiltersUseCase.addDomain(domain) }
    }

    @discardableResult
    public func removeDomain(_ domain: String) async throws -> StoryFilters {
        try await performMutation { try await storyFiltersUseCase.removeDomain(domain) }
    }

    private func performMutation(_ operation: () async throws -> StoryFilters) async throws -> StoryFilters {
        mutationGeneration += 1
        activeMutationCount += 1
        defer {
            activeMutationCount -= 1
            mutationGeneration += 1
            if activeMutationCount == 0, externalRefreshPending {
                scheduleExternalRefresh()
            }
        }
        let previous = filters
        let updated = try await operation()
        filters = updated
        if updated != previous {
            notificationCenter.post(name: .storyFiltersDidChange, object: nil)
        }
        return updated
    }

    private func scheduleExternalRefresh() {
        externalRefreshPending = true
        guard externalRefreshTask == nil, activeMutationCount == 0 else { return }
        externalRefreshPending = false
        let generation = mutationGeneration
        let useCase = storyFiltersUseCase
        externalRefreshTask = Task { @MainActor [weak self, useCase] in
            let loaded = await useCase.filters()
            guard !Task.isCancelled else { return }
            self?.completeExternalRefresh(loaded: loaded, generation: generation)
        }
    }

    private func completeExternalRefresh(loaded: StoryFilters, generation: Int) {
        externalRefreshTask = nil
        if generation != mutationGeneration || activeMutationCount > 0 {
            externalRefreshPending = true
        } else if loaded != filters {
            filters = loaded
            notificationCenter.post(name: .storyFiltersDidChange, object: nil)
        }
        if externalRefreshPending { scheduleExternalRefresh() }
    }
}
