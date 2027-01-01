//
//  FeedPaginator.swift
//  Feed
//

import Domain
import Foundation

/// A single page request produced by `FeedPaginator`.
/// Alternative feed sources (such as time-ranged Best) supply a page-fetching closure
/// accepting this request without duplicating filtering or pagination state.
public struct FeedPageRequest: Equatable, Sendable {
    public let page: Int
    public let cursorID: Int?

    public init(page: Int, cursorID: Int?) {
        self.page = page
        self.cursorID = cursorID
    }
}

public struct FeedPageStep: Sendable {
    public let allPosts: [Domain.Post]
    public let visiblePosts: [Domain.Post]
    public let hiddenPosts: [Domain.Post]
    public let reachedEnd: Bool
}

public struct FeedBatchResult: Sendable {
    public let allPosts: [Domain.Post]
    public let visiblePosts: [Domain.Post]
    public let hiddenPosts: [Domain.Post]
    public let fetchedPageCount: Int
    public let reachedEnd: Bool
}

/// Shared feed filtering and paging state machine.
/// Tracks raw fetched cursors independently of visible rows, deduplicates across pages,
/// handles end-of-results conditions, and advances up to `maxPagesPerBatch` pages when
/// filtering hides an entire page.
public struct FeedPaginator: Sendable {
    public static let defaultMaxPagesPerBatch = 5

    public private(set) var usesCursorPagination: Bool
    public private(set) var lastFetchedPage = 0
    public private(set) var lastFetchedCursorID: Int?
    public private(set) var hasReachedEnd = false

    public let maxPagesPerBatch: Int
    private var seenPostIDs: Set<Int> = []
    private var requestedCursors: Set<Int> = []

    public init(
        usesCursorPagination: Bool = false,
        maxPagesPerBatch: Int = defaultMaxPagesPerBatch
    ) {
        self.usesCursorPagination = usesCursorPagination
        self.maxPagesPerBatch = max(1, maxPagesPerBatch)
    }

    public mutating func reset(usesCursorPagination: Bool) {
        self.usesCursorPagination = usesCursorPagination
        lastFetchedPage = 0
        lastFetchedCursorID = nil
        hasReachedEnd = false
        seenPostIDs.removeAll(keepingCapacity: true)
        requestedCursors.removeAll(keepingCapacity: true)
    }

    public func nextRequest() -> FeedPageRequest? {
        guard !hasReachedEnd else { return nil }
        if lastFetchedPage == 0 {
            return FeedPageRequest(page: 1, cursorID: nil)
        }
        if usesCursorPagination {
            guard let cursor = lastFetchedCursorID,
                  cursor > 0,
                  !requestedCursors.contains(cursor)
            else {
                return nil
            }
            return FeedPageRequest(page: 1, cursorID: cursor)
        }
        return FeedPageRequest(page: lastFetchedPage + 1, cursorID: nil)
    }

    @discardableResult
    public mutating func consumePage(
        _ annotatedPosts: [Domain.Post],
        for request: FeedPageRequest,
        hasMore: Bool? = nil,
        shouldInclude: (Domain.Post) -> Bool
    ) -> FeedPageStep {
        if let cursor = request.cursorID {
            requestedCursors.insert(cursor)
        }

        guard !annotatedPosts.isEmpty else {
            hasReachedEnd = true
            return FeedPageStep(allPosts: [], visiblePosts: [], hiddenPosts: [], reachedEnd: true)
        }

        if hasMore == false { hasReachedEnd = true }
        lastFetchedPage = request.page
        let uniquePosts = annotatedPosts.filter { seenPostIDs.insert($0.id).inserted }

        if usesCursorPagination {
            let rawLastID = annotatedPosts.last?.id
            if rawLastID == nil
                || rawLastID == request.cursorID
                || rawLastID.map({ requestedCursors.contains($0) }) == true
                || uniquePosts.isEmpty {
                hasReachedEnd = true
            }
            lastFetchedCursorID = rawLastID
        }

        var visiblePosts: [Domain.Post] = []
        var hiddenPosts: [Domain.Post] = []
        visiblePosts.reserveCapacity(uniquePosts.count)

        for post in uniquePosts {
            if shouldInclude(post) {
                visiblePosts.append(post)
            } else {
                hiddenPosts.append(post)
            }
        }

        return FeedPageStep(
            allPosts: uniquePosts,
            visiblePosts: visiblePosts,
            hiddenPosts: hiddenPosts,
            reachedEnd: hasReachedEnd
        )
    }

    mutating func loadBatch(
        isolation: isolated (any Actor)? = #isolation,
        fetchPage: (FeedPageRequest) async throws -> FeedPageResult,
        annotate: ([Domain.Post]) async -> [Domain.Post],
        shouldContinue: () -> Bool = { true },
        onPageConsumed: (FeedPaginator, FeedPageStep) -> Void = { _, _ in },
        shouldInclude: (Domain.Post) -> Bool
    ) async throws -> FeedBatchResult? {
        var allPosts: [Domain.Post] = []
        var visiblePosts: [Domain.Post] = []
        var hiddenPosts: [Domain.Post] = []
        var fetchedPageCount = 0

        while visiblePosts.isEmpty, fetchedPageCount < maxPagesPerBatch, let request = nextRequest() {
            let page = try await fetchPage(request)
            guard shouldContinue() else { return nil }
            let annotatedPosts = await annotate(page.posts)
            guard shouldContinue() else { return nil }

            let step = consumePage(
                annotatedPosts, for: request, hasMore: page.hasMore, shouldInclude: shouldInclude
            )
            fetchedPageCount += 1
            allPosts.append(contentsOf: step.allPosts)
            visiblePosts.append(contentsOf: step.visiblePosts)
            hiddenPosts.append(contentsOf: step.hiddenPosts)
            onPageConsumed(self, step)
        }

        return FeedBatchResult(
            allPosts: allPosts,
            visiblePosts: visiblePosts,
            hiddenPosts: hiddenPosts,
            fetchedPageCount: fetchedPageCount,
            reachedEnd: hasReachedEnd
        )
    }
}
