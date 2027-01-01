//
//  FeedPaginatorTests.swift
//  FeedTests
//

import Domain
@testable import Feed
import Foundation
import Testing

@Suite("FeedPaginator")
struct FeedPaginatorTests {
    private func makePost(id: Int, isRead: Bool = false, title: String? = nil) -> Post {
        Post(
            id: id,
            url: URL(string: "https://example.com/\(id)")!,
            title: title ?? "Post \(id)",
            age: "1 hour ago",
            commentsCount: 5,
            by: "author\(id)",
            score: 10,
            postType: .news,
            upvoted: false,
            isRead: isRead
        )
    }

    @Test("Page-numbered paginator advances across all-hidden pages up to five pages")
    func pageNumberedStopsAfterFivePages() async throws {
        var paginator = FeedPaginator(usesCursorPagination: false)
        var requestedPages: [Int] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedPages.append(request.page)
                return FeedPageResult(posts: [makePost(id: request.page * 10 + 1, isRead: true)], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        let result = try #require(batch)
        #expect(requestedPages == [1, 2, 3, 4, 5])
        #expect(result.visiblePosts.isEmpty)
        #expect(result.hiddenPosts.map(\.id) == [11, 21, 31, 41, 51])
        #expect(result.fetchedPageCount == 5)
        #expect(result.reachedEnd == false)
        #expect(paginator.lastFetchedPage == 5)
        #expect(paginator.nextRequest() == FeedPageRequest(page: 6, cursorID: nil))
    }

    @Test("Page-numbered paginator stops as soon as page five yields a visible post")
    func pageNumberedStopsWhenPageFiveHasVisiblePost() async throws {
        var paginator = FeedPaginator(usesCursorPagination: false)
        var requestedPages: [Int] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedPages.append(request.page)
                let isRead = request.page < 5
                return FeedPageResult(posts: [makePost(id: request.page, isRead: isRead)], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        let result = try #require(batch)
        #expect(requestedPages == [1, 2, 3, 4, 5])
        #expect(result.visiblePosts.map(\.id) == [5])
        #expect(result.hiddenPosts.map(\.id) == [1, 2, 3, 4])
        #expect(result.reachedEnd == false)
        #expect(paginator.nextRequest() == FeedPageRequest(page: 6, cursorID: nil))
    }

    @Test("Page-numbered paginator stops immediately on empty response before five pages")
    func pageNumberedStopsOnEmptyResponse() async throws {
        var paginator = FeedPaginator(usesCursorPagination: false)
        var requestedPages: [Int] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedPages.append(request.page)
                return FeedPageResult(posts: request.page == 1 ? [makePost(id: 1, isRead: true)] : [], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        let result = try #require(batch)
        #expect(requestedPages == [1, 2])
        #expect(result.visiblePosts.isEmpty)
        #expect(result.hiddenPosts.map(\.id) == [1])
        #expect(result.reachedEnd == true)
        #expect(paginator.hasReachedEnd == true)
        #expect(paginator.nextRequest() == nil)
    }

    @Test("Cursor paginator uses last raw fetched ID even when trailing posts are hidden")
    func cursorUsesLastRawFetchedPostID() async throws {
        var paginator = FeedPaginator(usesCursorPagination: true)
        var requestedCursors: [Int?] = []

        let firstBatch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedCursors.append(request.cursorID)
                return FeedPageResult(posts: [
                    makePost(id: 100, isRead: false),
                    makePost(id: 99, isRead: true),
                    makePost(id: 98, isRead: true)
                ], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        #expect(firstBatch?.visiblePosts.map(\.id) == [100])
        #expect(paginator.lastFetchedCursorID == 98)
        #expect(paginator.nextRequest() == FeedPageRequest(page: 1, cursorID: 98))

        let secondBatch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedCursors.append(request.cursorID)
                return FeedPageResult(posts: [
                    makePost(id: 98, isRead: true),
                    makePost(id: 97, isRead: false)
                ], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        #expect(requestedCursors == [nil, 98])
        #expect(secondBatch?.visiblePosts.map(\.id) == [97])
        #expect(paginator.lastFetchedCursorID == 97)
    }

    @Test("Cursor paginator stops when cursor does not advance or repeats a seen page")
    func cursorStopsWhenCursorStalls() async throws {
        var paginator = FeedPaginator(usesCursorPagination: true)
        var requestedCursors: [Int?] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedCursors.append(request.cursorID)
                if request.cursorID == nil {
                    return FeedPageResult(posts: [makePost(id: 10, isRead: true), makePost(id: 9, isRead: true)], hasMore: nil)
                }
                return FeedPageResult(posts: [makePost(id: 9, isRead: true)], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        let result = try #require(batch)
        #expect(requestedCursors == [nil, 9])
        #expect(result.visiblePosts.isEmpty)
        #expect(result.hiddenPosts.map(\.id) == [10, 9])
        #expect(result.reachedEnd == true)
        #expect(paginator.nextRequest() == nil)
    }

    @Test("Cursor paginator stops on backwards duplicate cycle")
    func cursorStopsOnBackwardsCycle() async throws {
        var paginator = FeedPaginator(usesCursorPagination: true)
        var requestedCursors: [Int?] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                requestedCursors.append(request.cursorID)
                if request.cursorID == nil {
                    return FeedPageResult(posts: [makePost(id: 10, isRead: true), makePost(id: 9, isRead: true)], hasMore: nil)
                }
                return FeedPageResult(posts: [makePost(id: 9, isRead: true), makePost(id: 10, isRead: true)], hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { !$0.isRead }
        )

        let result = try #require(batch)
        #expect(requestedCursors == [nil, 9])
        #expect(result.reachedEnd == true)
        #expect(paginator.nextRequest() == nil)
    }

    @Test("Paginator deduplicates across pages and supports custom story predicates")
    func deduplicationAndCustomPredicate() async throws {
        var paginator = FeedPaginator(usesCursorPagination: false)

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                let posts: [Post] = switch request.page {
                case 1:
                    [
                        makePost(id: 1, title: "Who is hiring"),
                        makePost(id: 2, isRead: true, title: "Swift 6.4")
                    ]
                case 2:
                    [
                        makePost(id: 2, isRead: true, title: "Swift 6.4"),
                        makePost(id: 3, title: "SQLite Internals")
                    ]
                default:
                    []
                }
                return FeedPageResult(posts: posts, hasMore: nil)
            },
            annotate: { $0 },
            shouldInclude: { post in
                !post.isRead && !post.title.localizedCaseInsensitiveContains("hiring")
            }
        )

        let result = try #require(batch)
        #expect(result.visiblePosts.map(\.id) == [3])
        #expect(result.hiddenPosts.map(\.id) == [1, 2])
        #expect(result.fetchedPageCount == 2)
    }

    @Test("Paginator aborts immediately when shouldContinue returns false")
    func staleRequestAbortsWithoutConsuming() async throws {
        var paginator = FeedPaginator(usesCursorPagination: false)
        var shouldContinue = true
        var consumedSnapshots: [Int] = []

        let batch = try await paginator.loadBatch(
            fetchPage: { request in
                if request.page == 2 { shouldContinue = false }
                return FeedPageResult(posts: [makePost(id: request.page, isRead: true)], hasMore: nil)
            },
            annotate: { $0 },
            shouldContinue: { shouldContinue },
            onPageConsumed: { cursor, _ in consumedSnapshots.append(cursor.lastFetchedPage) },
            shouldInclude: { !$0.isRead }
        )

        #expect(batch == nil)
        #expect(consumedSnapshots == [1])
    }
}
