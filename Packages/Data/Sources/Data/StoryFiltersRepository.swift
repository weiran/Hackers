//
//  StoryFiltersRepository.swift
//  Data
//
//  Provides an iCloud-synchronised implementation of story filters.
//

import Domain
import Foundation

public actor StoryFiltersRepository: StoryFiltersUseCase {
    private enum Constants {
        static let filtersKey = "StoryFilters.rules"
    }

    private let store: UbiquitousKeyValueStoreProtocol
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var cachedFilters: StoryFilters = .empty
    private var hasLoadedCache = false
    private var cacheIsCorrupt = false
    private var cachedData: Data?

    public init(
        store: UbiquitousKeyValueStoreProtocol = NSUbiquitousKeyValueStore.default
    ) {
        self.store = store
        encoder = JSONEncoder()
        decoder = JSONDecoder()
    }

    public func filters() async -> StoryFilters {
        refreshCacheFromStore()
        return cachedFilters
    }

    @discardableResult
    public func addPhrase(_ phrase: String) async throws -> StoryFilters {
        try mutate { $0.addingPhrase(phrase) }
    }

    @discardableResult
    public func removePhrase(_ phrase: String) async throws -> StoryFilters {
        try mutate { $0.removingPhrase(phrase) }
    }

    @discardableResult
    public func addDomain(_ domain: String) async throws -> StoryFilters {
        try mutate { $0.addingDomain(domain) }
    }

    @discardableResult
    public func removeDomain(_ domain: String) async throws -> StoryFilters {
        try mutate { $0.removingDomain(domain) }
    }
}

private extension StoryFiltersRepository {
    func mutate(_ transform: (StoryFilters) -> StoryFilters) throws -> StoryFilters {
        // Observe the latest external snapshot so a delayed iCloud sync is not
        // overwritten by a stale local cache.
        refreshCacheFromStore()
        // A malformed payload is not an empty filter list. Refuse writes so raw bytes
        // and the last known-good snapshot remain intact.
        guard !cacheIsCorrupt else { throw HackersKitError.scraperError }

        let updated = transform(cachedFilters)
        guard updated != cachedFilters else { return cachedFilters }
        try persist(updated)
        cachedFilters = updated
        return updated
    }

    func refreshCacheFromStore() {
        _ = store.synchronize()
        let data = store.data(forKey: Constants.filtersKey)
        guard !hasLoadedCache || data != cachedData else { return }
        cachedData = data
        guard let data else {
            cachedFilters = .empty
            hasLoadedCache = true
            cacheIsCorrupt = false
            return
        }

        guard let decoded = try? decoder.decode(StoryFilters.self, from: data) else {
            hasLoadedCache = true
            cacheIsCorrupt = true
            return
        }

        cachedFilters = decoded
        hasLoadedCache = true
        cacheIsCorrupt = false
    }

    func persist(_ filters: StoryFilters) throws {
        let data = try encoder.encode(filters)
        store.set(data, forKey: Constants.filtersKey)
        cachedData = data
        _ = store.synchronize()
    }
}
