import AppIntents
import Data
import Domain
import Foundation
import WidgetKit

enum FeedChoice: String, AppEnum {
    case news, best, newest, ask, show, active, jobs

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Feed"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .news: "Top", .best: "Best", .newest: "New", .ask: "Ask", .show: "Show",
        .active: "Active", .jobs: "Jobs"
    ]
}

enum BookmarkOrder: String, AppEnum {
    case shuffle, recent, oldest

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Order"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .shuffle: "Shuffle", .recent: "Recently saved", .oldest: "Oldest first"
    ]
}

enum OpenDestination: String, AppEnum {
    case discussion, article

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Destination"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .discussion: "Discussion", .article: "Article"
    ]
}

struct StoriesOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Stories"

    @Parameter(title: "Feed", default: .news) var feed: FeedChoice
    @Parameter(title: "Prefer unread", default: true) var preferUnread: Bool
    @Parameter(title: "Open", default: .discussion) var destination: OpenDestination
}

struct BookmarkOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Bookmarks"

    @Parameter(title: "Order", default: .shuffle) var order: BookmarkOrder
    @Parameter(title: "Open", default: .discussion) var destination: OpenDestination
}

struct ShuffleBookmarks: AppIntent {
    static let title: LocalizedStringResource = "Shuffle bookmarks"
    static let isDiscoverable = false

    static var offset: Int {
        get { UserDefaults(suiteName: WidgetSnapshot.group)?.integer(forKey: "shuffleOffset") ?? 0 }
        set { UserDefaults(suiteName: WidgetSnapshot.group)?.set(newValue, forKey: "shuffleOffset") }
    }

    func perform() async throws -> some IntentResult {
        Self.offset += 1
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.bookmarksKind)
        return .result()
    }
}
