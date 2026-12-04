#if DEBUG
import Domain
import Foundation
import Networking
import Synchronization

final class UITestCommentPageNetwork: NetworkManagerProtocol {
    let post: Post
    let comments: [Comment]
    private let firstPageRequested = Mutex(false)
    private let secondPageFailed = Mutex(false)

    init(post: Post, comments: [Comment]) {
        self.post = post
        self.comments = comments
    }

    func getResponse(url: URL) async throws -> NetworkResponse {
        let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "p" })?.value
        let html: String
        switch page {
        case nil:
            // Fail if loading the next page causes the whole thread to start over.
            guard !markRequested(firstPageRequested) else { throw URLError(.badURL) }
            html = """
                <table class="fatitem">
                    <tr class="athing" id="\(post.id)">
                        <td><span class="titleline"><a href="\(post.url)">\(post.title)</a></span></td>
                    </tr>
                    <tr><td><a href="item?id=\(post.id)">\(post.commentsCount) comments</a></td></tr>
                </table>
                <table class="comment-tree">\(row(comments[0]))</table>
                <a class="morelink" href="item?id=\(post.id)&amp;p=2">More</a>
                """
        case "2":
            guard markRequested(secondPageFailed) else { throw URLError(.networkConnectionLost) }
            html = "<table class=\"comment-tree\">\(row(comments[1]))</table>"
        default:
            throw URLError(.badURL)
        }
        return NetworkResponse(body: html, statusCode: 200, finalURL: url)
    }

    func get(url: URL) async throws -> String { try await getResponse(url: url).body }
    func postResponse(url: URL, body: String) async throws -> NetworkResponse { throw URLError(.unsupportedURL) }
    func post(url: URL, body: String) async throws -> String { throw URLError(.unsupportedURL) }
    func clearCookies() {}
    func containsCookie(for url: URL) -> Bool { false }
    func containsCookie(named name: String, for url: URL) -> Bool { false }

    private func markRequested(_ flag: borrowing Mutex<Bool>) -> Bool {
        flag.withLock { requested in
            defer { requested = true }
            return requested
        }
    }

    private func row(_ comment: Comment) -> String {
        """
        <tr class="athing comtr" id="\(comment.id)">
            <td class="ind"><img width="0"></td>
            <td>
                <span class="comhead"><a class="hnuser">\(comment.by)</a></span>
                <div class="commtext">\(comment.text)</div>
            </td>
        </tr>
        """
    }
}
#endif
