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

    /// Retire the old widget-only copy. Reading history in the app stays intact.
    public static func removeLegacyReadCache() -> Bool {
        guard let file = file("read"), FileManager.default.fileExists(atPath: file.path) else { return false }
        do {
            try FileManager.default.removeItem(at: file)
            return true
        } catch {
            return false
        }
    }

    public func visibleStories(applying filters: StoryFilters, limit: Int? = nil) -> [WidgetStory] {
        let filtered = filters.isEmpty
            ? stories
            : stories.filter { !filters.matches(title: $0.title, url: $0.url) }
        if let limit {
            return Array(filtered.prefix(limit))
        }
        return filtered
    }
}

public struct WidgetStoryFilters: Codable, Equatable, Sendable {
    public let filters: StoryFilters

    public init(filters: StoryFilters) {
        self.filters = filters
    }

    private static var defaultFileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.group)?
            .appendingPathComponent("widget-story-filters.json")
    }

    public static func load(from fileURL: URL? = nil) -> StoryFilters {
        guard let url = fileURL ?? defaultFileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(Self.self, from: data)
        else { return .empty }
        return decoded.filters
    }

    @discardableResult
    public static func save(_ filters: StoryFilters, to fileURL: URL? = nil) -> Bool {
        guard let url = fileURL ?? defaultFileURL else { return false }
        do {
            try JSONEncoder().encode(Self(filters: filters)).write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
