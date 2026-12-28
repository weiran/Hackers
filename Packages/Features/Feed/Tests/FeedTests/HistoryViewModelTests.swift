//
//  HistoryViewModelTests.swift
//  FeedTests
//

import Domain
import Foundation
@testable import Feed
import Shared
import Testing

@Suite("HistoryViewModel", .serialized)
@MainActor
struct HistoryViewModelTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func makePost(id: Int, isBookmarked: Bool = false) -> Post {
        Post(
            id: id,
            url: URL(string: "https://example.com/\(id)")!,
            title: "Story \(id)",
            age: "1h",
            commentsCount: 4,
            by: "user\(id)",
            score: 10,
            postType: .news,
            upvoted: false,
            isBookmarked: isBookmarked,
            isRead: true
        )
    }

    @Test("History is grouped by day with newest entries first")
    func groupsByDayNewestFirst() async {
        let now = date("2026-12-28T12:00:00Z")
        let entries = [
            HistoryItem(post: makePost(id: 1), openedAt: date("2026-12-28T11:00:00Z")),
            HistoryItem(post: makePost(id: 2), openedAt: date("2026-12-28T08:00:00Z")),
            HistoryItem(post: makePost(id: 3), openedAt: date("2026-12-27T22:00:00Z")),
            HistoryItem(post: makePost(id: 4), openedAt: date("2026-12-25T09:00:00Z"))
        ]
        let useCase = HistoryUseCaseStub(items: entries)
        let viewModel = HistoryViewModel(
            historyController: HistoryController(historyUseCase: useCase),
            bookmarksController: BookmarksController(bookmarksUseCase: BookmarksUseCaseStub())
        )

        await viewModel.loadHistory()

        let sections = viewModel.sections(now: now, calendar: calendar)
        #expect(sections.count == 3)
        #expect(sections.map(\.title).prefix(2) == ["Today", "Yesterday"])
        #expect(sections.map { $0.items.map(\.post.id) } == [[1, 2], [3], [4]])
    }

    @Test("History annotates bookmark state and refreshes annotations")
    func annotatesBookmarks() async throws {
        let entries = [
            HistoryItem(post: makePost(id: 1), openedAt: date("2026-12-28T11:00:00Z")),
            HistoryItem(post: makePost(id: 2), openedAt: date("2026-12-28T10:00:00Z"))
        ]
        let useCase = HistoryUseCaseStub(items: entries)
        let bookmarksUseCase = BookmarksUseCaseStub(posts: [makePost(id: 2, isBookmarked: true)])
        let bookmarksController = BookmarksController(bookmarksUseCase: bookmarksUseCase)
        let viewModel = HistoryViewModel(
            historyController: HistoryController(historyUseCase: useCase),
            bookmarksController: bookmarksController
        )

        await viewModel.loadHistory()
        #expect(viewModel.items.first(where: { $0.post.id == 1 })?.post.isBookmarked == false)
        #expect(viewModel.items.first(where: { $0.post.id == 2 })?.post.isBookmarked == true)

        _ = await bookmarksController.toggle(post: makePost(id: 1))
        try await Task.sleep(for: .milliseconds(30))
        #expect(viewModel.items.first(where: { $0.post.id == 1 })?.post.isBookmarked == true)
    }

    @Test("Removing a story updates the history list")
    func removesStory() async {
        let entries = [
            HistoryItem(post: makePost(id: 1), openedAt: date("2026-12-28T11:00:00Z")),
            HistoryItem(post: makePost(id: 2), openedAt: date("2026-12-28T10:00:00Z"))
        ]
        let useCase = HistoryUseCaseStub(items: entries)
        let viewModel = HistoryViewModel(
            historyController: HistoryController(historyUseCase: useCase),
            bookmarksController: BookmarksController(bookmarksUseCase: BookmarksUseCaseStub())
        )
        await viewModel.loadHistory()

        await viewModel.remove(postID: 1)

        #expect(viewModel.items.map(\.post.id) == [2])
        #expect(await useCase.items.map(\.post.id) == [2])
    }

    @Test("Replacing a post keeps its history position and opened date")
    func replacePostPreservesPosition() async {
        let openedAt = date("2026-12-28T11:00:00Z")
        let entries = [
            HistoryItem(post: makePost(id: 1), openedAt: openedAt),
            HistoryItem(post: makePost(id: 2), openedAt: date("2026-12-28T10:00:00Z"))
        ]
        let viewModel = HistoryViewModel(
            historyController: HistoryController(historyUseCase: HistoryUseCaseStub(items: entries)),
            bookmarksController: BookmarksController(bookmarksUseCase: BookmarksUseCaseStub())
        )
        await viewModel.loadHistory()

        var updated = makePost(id: 1)
        updated.score = 999
        viewModel.replacePost(updated)

        #expect(viewModel.items.first?.post.score == 999)
        #expect(viewModel.items.first?.openedAt == openedAt)
        #expect(viewModel.items.map(\.post.id) == [1, 2])
    }

    @Test("History change notifications reload the list")
    func observesHistoryNotifications() async throws {
        let useCase = HistoryUseCaseStub(items: [])
        let controller = HistoryController(historyUseCase: useCase)
        let viewModel = HistoryViewModel(
            historyController: controller,
            bookmarksController: BookmarksController(bookmarksUseCase: BookmarksUseCaseStub())
        )
        await viewModel.loadHistory()
        #expect(viewModel.items.isEmpty)

        await controller.recordVisit(post: makePost(id: 7))
        try await waitUntil { viewModel.items.map(\.post.id) == [7] }
        #expect(viewModel.items.map(\.post.id) == [7])
    }

    private func waitUntil(_ predicate: @MainActor () -> Bool) async throws {
        for _ in 0 ..< 100 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for history view model update")
    }
}

private actor HistoryUseCaseStub: HistoryUseCase {
    var items: [HistoryItem]

    init(items: [HistoryItem] = []) {
        self.items = items
    }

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
}

private final class BookmarksUseCaseStub: BookmarksUseCase, @unchecked Sendable {
    private var posts: [Post]

    init(posts: [Post] = []) {
        self.posts = posts
    }

    func bookmarkedIDs() async -> Set<Int> {
        Set(posts.map(\.id))
    }

    func bookmarkedPosts() async -> [Post] {
        posts
    }

    @discardableResult
    func toggleBookmark(post: Post) async throws -> Bool {
        if let index = posts.firstIndex(where: { $0.id == post.id }) {
            posts.remove(at: index)
            return false
        }
        var mutablePost = post
        mutablePost.isBookmarked = true
        posts.append(mutablePost)
        return true
    }
}
