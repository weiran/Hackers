import Data
import Domain
import Foundation
import Observation

@MainActor
@Observable
final class ProfileModel {
    let newest = ProfileHistoryModel(kind: .posts, sort: .recent)
    let popular = ProfileHistoryModel(kind: .posts, sort: .popular)
    let comments = ProfileHistoryModel(kind: .comments, sort: .recent)
    // Both post orders can contain the same submission. Keep session-specific
    // vote results across tab switches and refreshes of the public search index.
    var votedPosts: [Int: Post] = [:]
    private(set) var profile: PublicProfile?
    private(set) var missing = false
    private(set) var failed = false
    private var request = 0

    func loadProfile(_ username: String, repository: ProfileRepository) async {
        request += 1
        let current = request
        failed = false
        do {
            let result = try await repository.profile(for: username)
            guard request == current, !Task.isCancelled else { return }
            profile = result
            missing = result == nil
        } catch {
            if request == current, !Task.isCancelled { failed = true }
        }
    }
}

@MainActor
@Observable
final class ProfileHistoryModel {
    let kind: ProfileHistory
    let sort: SearchSort
    private(set) var items: [ProfileItem] = []
    private(set) var nextPage: Int? = 0
    private(set) var failedPage: Int?
    private(set) var refreshing = false
    private var request = 0

    init(kind: ProfileHistory, sort: SearchSort) {
        self.kind = kind
        self.sort = sort
    }

    func load(_ username: String, repository: ProfileRepository, refreshing: Bool = false) async {
        guard let page = refreshing ? 0 : nextPage else { return }
        request += 1
        let current = request
        self.refreshing = refreshing
        defer { if request == current { self.refreshing = false } }
        do {
            let result = try await repository.history(for: username, kind: kind, sort: sort, page: page)
            guard request == current, !Task.isCancelled else { return }
            if page == 0 { items = [] }
            var seen = Set(items.map(\.id))
            items.append(contentsOf: result.items.filter { seen.insert($0.id).inserted })
            nextPage = result.nextPage
            failedPage = nil
        } catch {
            if request == current, !Task.isCancelled { failedPage = page }
        }
    }
}
