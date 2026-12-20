import Data
import SwiftUI
import WidgetKit

@main
struct HackersWidgets: WidgetBundle {
    var body: some Widget {
        StoriesWidget()
        BookmarksWidget()
    }
}

struct StoriesWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshot.storiesKind, intent: StoriesOptions.self,
                               provider: StoriesProvider()) { entry in
            StoryWidgetView(entry: entry)
        }
        .configurationDisplayName("Stories")
        .description("Read the latest stories from your favourite Hacker News feed.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct BookmarksWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshot.bookmarksKind, intent: BookmarkOptions.self,
                               provider: BookmarksProvider()) { entry in
            StoryWidgetView(entry: entry)
                .privacySensitive()
        }
        .configurationDisplayName("Bookmarks")
        .description("Return to stories you saved in Hackers.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
