import Domain
import Foundation

/// Shared across the app and extension. Never serialize a full post (vote URLs contain credentials).
public struct WidgetStory: Codable, Sendable, Identifiable, Equatable {
    public let id: Int
    public let title: String
    public let url: URL
    public let by: String
    public let score: Int
    public let comments: Int
    public let isJob: Bool

    public init(_ post: Post) {
        id = post.id
        title = post.title
        url = post.url
        by = post.by
        score = post.score
        comments = post.commentsCount
        isJob = post.postType == .jobs
    }
}

public struct WidgetSnapshot: Codable, Sendable {
    public static let group = "group.com.weiranzhang.Hackers"
    public static let storiesKind = "HackersStories"
    public static let bookmarksKind = "HackersBookmarks"
    public let updated: Date
    public let stories: [WidgetStory]

    public init(posts: [Post]) {
        updated = .now
        stories = posts.map(WidgetStory.init)
    }

    private static func file(_ key: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("widget-\(key).json")
    }

    public static func load(_ type: PostType) -> Self? {
        guard let file = file(type.rawValue), let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    @discardableResult
    public func save(_ type: PostType) -> Bool {
        guard let file = Self.file(type.rawValue) else { return false }
        do {
            try JSONEncoder().encode(self).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static var readIDs: Set<Int> {
        guard let file = file("read"), let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode(Set<Int>.self, from: data)) ?? []
    }

    public static func updateReadIDs(_ ids: Set<Int>) -> Bool {
        guard let file = file("read"), ids != readIDs else { return false }
        do {
            try JSONEncoder().encode(ids).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
