import Data
import Domain
import Foundation
import Networking
import WidgetKit

struct StoryEntry: TimelineEntry {
    let date: Date
    let source: PostType
    let stories: [WidgetStory]
    var destination: OpenDestination = .discussion
    var shuffle = false

    func link(_ story: WidgetStory) -> URL? {
        let route = "com.weiranzhang.Hackers://widget?id=\(story.id)&source=\(source.rawValue)"
        return URL(string: route + "&open=\(destination.rawValue)")
    }

    static func sample(_ source: PostType) -> Self {
        let samples = [
            ("How SQLite survives a power failure", "sqlite.org", 312, 84),
            ("The lost art of reading a map", "outdoorlife.com", 149, 37),
            ("Ask HN: What have you kept running for 20 years?", "news.ycombinator.com", 268, 156),
            ("A tiny compiler written in a weekend", "compilerbook.com", 97, 21)
        ]
        let stories = samples.enumerated().map { index, item in
            WidgetStory(Post(id: index + 1, url: URL(string: "https://\(item.1)")!,
                             title: item.0, age: "", commentsCount: item.3, by: "tinypixel",
                             score: item.2, postType: source, upvoted: false))
        }
        return Self(date: .now, source: source, stories: stories, shuffle: source == .bookmarks)
    }
}

struct StoriesProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StoryEntry { .sample(.news) }

    func snapshot(for configuration: StoriesOptions, in context: Context) async -> StoryEntry {
        let type = PostType(rawValue: configuration.feed.rawValue) ?? .news
        guard let cached = WidgetSnapshot.load(type) else { return .sample(type) }
        return entry(configuration, type, cached)
    }

    func timeline(for configuration: StoriesOptions, in context: Context) async -> Timeline<StoryEntry> {
        let type = PostType(rawValue: configuration.feed.rawValue) ?? .news
        var cache = WidgetSnapshot.load(type)
        // Read-state changes can reload several widget instances at once.
        if (cache?.updated.timeIntervalSinceNow ?? -.infinity) < -900 {
            let session = URLSessionConfiguration.ephemeral
            session.timeoutIntervalForResource = 12
            let repository = PostRepository(networkManager: NetworkManager(session: URLSession(configuration: session)))
            if let posts = try? await repository.getPosts(type: type, page: 1, nextId: nil), !posts.isEmpty {
                let fresh = WidgetSnapshot(posts: posts)
                fresh.save(type)
                cache = fresh
            }
        }
        let result = entry(configuration, type, cache)
        return Timeline(entries: [result], policy: .after(.now.addingTimeInterval(1800)))
    }

    private func entry(_ options: StoriesOptions, _ type: PostType, _ cache: WidgetSnapshot?) -> StoryEntry {
        var stories = cache?.stories ?? []
        if options.preferUnread {
            let read = WidgetSnapshot.readIDs
            stories = stories.filter { !read.contains($0.id) } + stories.filter { read.contains($0.id) }
        }
        return StoryEntry(date: cache?.updated ?? .now, source: type,
                          stories: Array(stories.prefix(4)), destination: options.destination)
    }
}

struct BookmarksProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StoryEntry { .sample(.bookmarks) }

    func snapshot(for configuration: BookmarkOptions, in context: Context) async -> StoryEntry {
        context.isPreview ? .sample(.bookmarks) : entry(configuration)
    }

    func timeline(for configuration: BookmarkOptions, in context: Context) async -> Timeline<StoryEntry> {
        let tomorrow = Calendar.current.dateInterval(of: .day, for: .now)?.end ?? .now.addingTimeInterval(86400)
        return Timeline(entries: [entry(configuration)], policy: .after(tomorrow))
    }

    private func entry(_ options: BookmarkOptions) -> StoryEntry {
        var stories = WidgetSnapshot.load(.bookmarks)?.stories ?? []
        switch options.order {
        case .recent: break
        case .oldest: stories.reverse()
        case .shuffle:
            if stories.count > 1 {
                // A stable permutation keeps unrelated timeline reloads from changing the selection.
                stories.sort { UInt64($0.id) &* 0x9E3779B97F4A7C15 < UInt64($1.id) &* 0x9E3779B97F4A7C15 }
                let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                let start = (day + ShuffleBookmarks.offset) % stories.count
                stories = Array(stories[start...] + stories[..<start])
            }
        }
        return StoryEntry(date: .now, source: .bookmarks, stories: Array(stories.prefix(4)),
                          destination: options.destination, shuffle: options.order == .shuffle && stories.count > 1)
    }
}
