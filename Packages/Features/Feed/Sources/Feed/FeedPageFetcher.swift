import Domain
import Foundation

struct FeedPageResult: Sendable {
    let posts: [Domain.Post]
    /// `nil` for sources without an explicit end (HN page numbers); otherwise
    /// whether another page is available.
    let hasMore: Bool?
}

/// Selects the source for a feed page and returns raw posts. Filtering,
/// annotation, deduplication and pagination state stay in `FeedViewModel`.
struct FeedPageFetcher: Sendable {
    let postUseCase: any PostUseCase
    let searchUseCase: any SearchUseCase
    let searchHitsPerPage: Int

    func fetchPage(
        postType: Domain.PostType,
        bestRange: BestRange,
        page: Int,
        nextId: Int?
    ) async throws -> FeedPageResult {
        if postType == .best {
            switch bestRange {
            case .day, .week:
                let posts = try await postUseCase.getBestPosts(range: bestRange, page: page)
                return FeedPageResult(posts: posts, hasMore: nil)
            case .month, .year:
                guard let dateRange = bestRange.searchDateRange else {
                    throw HackersKitError.requestFailure
                }
                let results = try await searchUseCase.searchPosts(
                    query: "",
                    author: nil,
                    sort: .popular,
                    dateRange: dateRange,
                    page: max(page - 1, 0),
                    hitsPerPage: searchHitsPerPage
                )
                return FeedPageResult(posts: results.posts, hasMore: results.hasMore)
            case .default:
                break
            }
        }

        let posts = try await postUseCase.getPosts(type: postType, page: page, nextId: nextId)
        return FeedPageResult(posts: posts, hasMore: nil)
    }
}
