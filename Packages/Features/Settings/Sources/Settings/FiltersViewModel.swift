//
//  FiltersViewModel.swift
//  Settings
//

import Domain
import Foundation
import Observation
import Shared

@MainActor
@Observable
public final class FiltersViewModel {
    @ObservationIgnored private let storyFiltersController: StoryFiltersController
    public private(set) var errorMessage: String?

    public var phrases: [String] {
        storyFiltersController.filters.phrases
    }

    public var domains: [String] {
        storyFiltersController.filters.domains
    }

    public var totalCount: Int {
        storyFiltersController.filters.count
    }

    public init(
        storyFiltersController: StoryFiltersController = DependencyContainer.shared.makeStoryFiltersController()
    ) {
        self.storyFiltersController = storyFiltersController
    }

    public func load() async {
        _ = await storyFiltersController.refreshFilters()
    }

    public func canAddPhrase(_ raw: String) -> Bool {
        StoryFilters.normalizePhrase(raw) != nil
    }

    public func canAddDomain(_ raw: String) -> Bool {
        StoryFilters.normalizeDomain(raw) != nil
    }

    @discardableResult
    public func addPhrase(_ raw: String) async -> Bool {
        guard canAddPhrase(raw) else { return false }
        do {
            _ = try await storyFiltersController.addPhrase(raw)
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Couldn’t save filters right now. Please try again."
            return false
        }
    }

    public func removePhrases(at offsets: IndexSet) async {
        let targets = offsets.compactMap { index in
            phrases.indices.contains(index) ? phrases[index] : nil
        }
        for phrase in targets {
            await removePhrase(phrase)
        }
    }

    public func removePhrase(_ phrase: String) async {
        do {
            _ = try await storyFiltersController.removePhrase(phrase)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn’t update filters right now. Please try again."
        }
    }

    @discardableResult
    public func addDomain(_ raw: String) async -> Bool {
        guard canAddDomain(raw) else { return false }
        do {
            _ = try await storyFiltersController.addDomain(raw)
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Couldn’t save filters right now. Please try again."
            return false
        }
    }

    public func removeDomains(at offsets: IndexSet) async {
        let targets = offsets.compactMap { index in
            domains.indices.contains(index) ? domains[index] : nil
        }
        for domain in targets {
            await removeDomain(domain)
        }
    }

    public func removeDomain(_ domain: String) async {
        do {
            _ = try await storyFiltersController.removeDomain(domain)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn’t update filters right now. Please try again."
        }
    }

    public func clearError() {
        errorMessage = nil
    }
}
