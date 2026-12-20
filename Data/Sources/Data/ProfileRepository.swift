import Domain
import Foundation
import Networking

public struct PublicProfile: Sendable {
    public let user: User
    public let about: AttributedString
}

public enum ProfileHistory: String, Sendable {
    case posts = "story"
    case comments = "comment"
}

public enum ProfileItem: Identifiable, Sendable {
    case post(Post)
    case comment(id: Int, storyID: Int?, title: String, date: Date, text: String)

    public var id: Int {
        switch self {
        case let .post(post): post.id
        case let .comment(id, _, _, _, _): id
        }
    }
}

public struct ProfilePage: Sendable {
    public let items: [ProfileItem]
    public let nextPage: Int?
}

public actor ProfileRepository {
    private let fetch: @Sendable (URL) async throws -> String

    public init(network: NetworkManagerProtocol = NetworkManager()) {
        fetch = { try await network.get(url: $0) }
    }

    public init(fetch: @escaping @Sendable (URL) async throws -> String) {
        self.fetch = fetch
    }

    public func profile(for username: String) async throws -> PublicProfile? {
        guard let url = URL(string: "https://hacker-news.firebaseio.com/v0/user/\(username).json"),
              Self.valid(username) else { throw URLError(.badURL) }
        let body = try await fetch(url)
        guard let record = try JSONDecoder().decode(Record?.self, from: Data(body.utf8)),
              record.id == username else { return nil }
        return PublicProfile(
            user: User(username: username, karma: record.karma, joined: Date(timeIntervalSince1970: record.created)),
            about: CommentHTMLParser.parseSubmissionText(record.about ?? "")
        )
    }

    public func history(
        for username: String, kind: ProfileHistory, sort: SearchSort, page: Int
    ) async throws -> ProfilePage {
        let endpoint = kind == .posts && sort == .popular ? "search" : "search_by_date"
        guard Self.valid(username),
              var components = URLComponents(string: "https://hn.algolia.com/api/v1/\(endpoint)")
        else { throw URLError(.badURL) }
        components.queryItems = [
            URLQueryItem(name: "tags", value: "\(kind.rawValue),author_\(username)"),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "hitsPerPage", value: "20")
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        let body = try await fetch(url)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(Results.self, from: Data(body.utf8))
        let items = result.hits.compactMap { hit -> ProfileItem? in
            guard hit.author == username, let id = Int(hit.objectID), id > 0 else { return nil }
            let date = Date(timeIntervalSince1970: hit.createdAtI)
            if kind == .comments {
                guard let html = hit.commentText else { return nil }
                let text = Self.text(html)
                guard !text.isEmpty else { return nil }
                return .comment(id: id, storyID: hit.storyId, title: hit.storyTitle ?? "Discussion",
                                date: date, text: text)
            }
            guard let itemURL = URL(string: "https://news.ycombinator.com/item?id=\(id)") else { return nil }
            let externalURL = hit.url.flatMap { URL(string: $0) }.flatMap { url -> URL? in
                guard let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil else { return nil }
                return url
            }
            return .post(Post(
                id: id, url: externalURL ?? itemURL, title: hit.title ?? "Discussion",
                age: date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)),
                commentsCount: hit.numComments ?? 0,
                by: username, score: hit.points ?? 0, postType: .news, upvoted: false
            ))
        }
        return ProfilePage(items: items, nextPage: page + 1 < result.nbPages ? page + 1 : nil)
    }

    private static func valid(_ username: String) -> Bool {
        !username.isEmpty && username.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    private static func text(_ html: String) -> String {
        CommentHTMLParser.plainText(fromHTML: html.replacingOccurrences(of: "<p>", with: "\n\n")
            .replacingOccurrences(of: "<br>", with: "\n"))
    }

    private struct Record: Decodable {
        let id: String
        let karma: Int
        let created: TimeInterval
        let about: String?
    }

    private struct Results: Decodable {
        let hits: [Hit]
        let nbPages: Int
    }

    private struct Hit: Decodable {
        let objectID: String
        let author: String?
        let url: String?
        let title: String?
        let storyId: Int?
        let storyTitle: String?
        let commentText: String?
        let createdAtI: TimeInterval
        let points: Int?
        let numComments: Int?
    }
}
