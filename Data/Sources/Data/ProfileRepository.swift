import Domain
import Foundation
import Networking

public struct PublicProfile: Sendable {
    public let user: User
    public let about: String
}

public enum ProfileHistory: String, Sendable {
    case posts = "story"
    case comments = "comment"
}

public struct ProfileItem: Identifiable, Sendable {
    public let id: Int
    public let storyID: Int?
    public let domain: String?
    public let title: String
    public let date: Date
    public let comment: String?
    public let points: Int?
    public let replies: Int?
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
            about: Self.text(record.about ?? "")
        )
    }

    public func history(for username: String, kind: ProfileHistory, page: Int) async throws -> ProfilePage {
        guard Self.valid(username),
              var components = URLComponents(string: "https://hn.algolia.com/api/v1/search_by_date")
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
            let comment = hit.commentText.map(Self.text)
            if kind == .comments && (comment ?? "").isEmpty { return nil }
            return ProfileItem(
                id: id,
                storyID: hit.storyId,
                domain: hit.url.flatMap { URL(string: $0)?.host() },
                title: hit.title ?? hit.storyTitle ?? "Discussion",
                date: Date(timeIntervalSince1970: hit.createdAtI),
                comment: comment,
                points: hit.points,
                replies: hit.numComments
            )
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
