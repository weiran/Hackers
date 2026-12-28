//
//  PostRepository+Networking.swift
//  Data
//
//  Split networking helpers from PostRepository to reduce file length
//

import Domain
import Foundation
import SwiftSoup

extension PostRepository {
    // MARK: - Networking helpers

    /// Upper bound on how many comment pages to fetch for a single thread. Hacker News
    /// paginates comments roughly 30 per page behind a `<a class="morelink">` link; without
    /// following it we only ever see the first page. The bound keeps a pathological or
    /// transient response chain from triggering unbounded requests.
    private static let maxPostPages = 50
    private static let commentPageBackoff: [Duration] = [.milliseconds(400), .seconds(1)]
    private static let transientCommentPageStatuses: Set<Int> = [408, 500, 502, 503, 504]
    private static let transientCommentPageErrors: Set<URLError.Code> = [
        .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed
    ]

    private struct CommentPageHTTPError: Error {
        let statusCode: Int
    }

    func fetchPostsHtml(type: PostType, page: Int, nextId: Int) async throws -> String {
        let url: URL
        if type.usesCursorPagination {
            guard let constructedURL = URL(
                string: "https://news.ycombinator.com/\(type.rawValue)?next=\(nextId)",
            ) else {
                throw HackersKitError.requestFailure
            }
            url = constructedURL
        } else if type == .active {
            guard let constructedURL = URL(
                string: "https://news.ycombinator.com/active?p=\(page)",
            ) else {
                throw HackersKitError.requestFailure
            }
            url = constructedURL
        } else {
            guard let constructedURL = URL(
                string: "https://news.ycombinator.com/\(type.rawValue)?p=\(page)",
            ) else {
                throw HackersKitError.requestFailure
            }
            url = constructedURL
        }
        return try await networkManager.get(url: url)
    }

    func fetchBestPostsHtml(range: BestRange, page: Int) async throws -> String {
        guard let hours = range.hackerNewsHours else {
            throw HackersKitError.requestFailure
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.ycombinator.com"
        components.path = "/best"
        var queryItems = [URLQueryItem(name: "h", value: String(hours))]
        if page > 1 {
            queryItems.append(URLQueryItem(name: "p", value: String(page)))
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            throw HackersKitError.requestFailure
        }
        return try await networkManager.get(url: url)
    }

    /// Fetches the full HTML for an item page, following Hacker News' comment pagination.
    ///
    /// HN serves comments roughly 30 per page behind a `<a class="morelink" href="...&p=N">`
    /// link. We fetch pages iteratively and concatenate the HTML so the comment parser sees
    /// the whole thread. Iteration is bounded by `maxPostPages` so a transient or
    /// pathological response chain cannot trigger unbounded requests.
    ///
    /// Interactive reads recover transient failures on the affected page so the pages
    /// already fetched remain usable. Submission reconciliation owns its own request policy.
    func fetchPostHtml(id: Int, retryingPageRequests: Bool = false) async throws -> String {
        var combined = ""
        var page = 1
        var hasMore = true

        while hasMore, page <= Self.maxPostPages {
            guard let url = hackerNewsURL(id: id, page: page) else {
                throw HackersKitError.requestFailure
            }
            let html = try await (retryingPageRequests ? fetchCommentPage(at: url) : networkManager.get(url: url))
            combined += html
            hasMore = try hasMoreComments(in: html)
            page += 1
        }

        guard !hasMore else {
            throw HackersKitError.scraperError
        }
        return combined
    }

    private func fetchCommentPage(at url: URL) async throws -> String {
        var backoff = Self.commentPageBackoff.makeIterator()
        while true {
            try Task.checkCancellation()
            do {
                let response = try await networkManager.getResponse(url: url)
                guard (200...299).contains(response.statusCode) else {
                    throw CommentPageHTTPError(statusCode: response.statusCode)
                }
                return response.body
            } catch {
                guard Self.isTransientCommentPageError(error), let delay = backoff.next() else {
                    if error is CommentPageHTTPError {
                        throw URLError(.badServerResponse)
                    }
                    throw error
                }
                try await Task.sleep(for: delay)
            }
        }
    }

    private static func isTransientCommentPageError(_ error: Error) -> Bool {
        if let response = error as? CommentPageHTTPError {
            return transientCommentPageStatuses.contains(response.statusCode)
        }
        guard let transport = error as? URLError else { return false }
        return transientCommentPageErrors.contains(transport.code)
    }

    /// Returns true when `html` contains a `morelink`, indicating another comment page.
    private func hasMoreComments(in html: String) throws -> Bool {
        let document = try SwiftSoup.parse(html)
        return try !document.select("a.morelink").isEmpty()
    }

    func hackerNewsURL(id: Int, page: Int = 1) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.ycombinator.com"
        components.path = "/item"
        var queryItems = [URLQueryItem(name: "id", value: String(id))]
        if page > 1 {
            queryItems.append(URLQueryItem(name: "p", value: String(page)))
        }
        components.queryItems = queryItems
        return components.url
    }
}
