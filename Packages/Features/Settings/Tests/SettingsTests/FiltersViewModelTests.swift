//
//  FiltersViewModelTests.swift
//  SettingsTests
//

import Domain
import Foundation
@testable import Settings
import Shared
import Testing

@Suite("FiltersViewModel")
@MainActor
struct FiltersViewModelTests {
    @Test("Loads, adds, and removes phrases and domains")
    func loadsAddsAndRemovesFilters() async {
        let useCase = StubStoryFiltersUseCase(
            filters: StoryFilters(phrases: ["is hiring"], domains: ["example.com"])
        )
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: NotificationCenter())
        let viewModel = FiltersViewModel(storyFiltersController: controller)

        await viewModel.load()
        #expect(viewModel.phrases == ["is hiring"])
        #expect(viewModel.domains == ["example.com"])
        #expect(viewModel.totalCount == 2)

        #expect(await viewModel.addPhrase("  crypto  "))
        #expect(viewModel.phrases == ["is hiring", "crypto"])

        #expect(await viewModel.addDomain("https://www.Sub.Example.org/post"))
        #expect(viewModel.domains == ["example.com", "sub.example.org"])

        await viewModel.removePhrases(at: IndexSet(integer: 0))
        #expect(viewModel.phrases == ["crypto"])

        await viewModel.removeDomains(at: IndexSet(integer: 1))
        #expect(viewModel.domains == ["example.com"])
    }

    @Test("Validates phrase and domain drafts before enabling add")
    func validatesDrafts() {
        let useCase = StubStoryFiltersUseCase()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: NotificationCenter())
        let viewModel = FiltersViewModel(storyFiltersController: controller)

        #expect(!viewModel.canAddPhrase(""))
        #expect(!viewModel.canAddPhrase("   "))
        #expect(viewModel.canAddPhrase("is hiring"))

        #expect(!viewModel.canAddDomain(""))
        #expect(!viewModel.canAddDomain("not a domain"))
        #expect(!viewModel.canAddDomain("example"))
        #expect(viewModel.canAddDomain("example.com"))
        #expect(viewModel.canAddDomain("https://www.example.com/article"))
    }

    @Test("Surfaces error message when filter persistence fails")
    func surfacesErrorOnFailure() async {
        let useCase = FailingStoryFiltersUseCase()
        let controller = StoryFiltersController(storyFiltersUseCase: useCase, notificationCenter: NotificationCenter())
        let viewModel = FiltersViewModel(storyFiltersController: controller)

        #expect(await viewModel.addPhrase("crypto") == false)
        #expect(viewModel.errorMessage != nil)

        viewModel.clearError()
        #expect(viewModel.errorMessage == nil)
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

private actor FailingStoryFiltersUseCase: StoryFiltersUseCase {
    func filters() async -> StoryFilters { .empty }
    func addPhrase(_: String) async throws -> StoryFilters { throw HackersKitError.scraperError }
    func removePhrase(_: String) async throws -> StoryFilters { throw HackersKitError.scraperError }
    func addDomain(_: String) async throws -> StoryFilters { throw HackersKitError.scraperError }
    func removeDomain(_: String) async throws -> StoryFilters { throw HackersKitError.scraperError }
}
