//
//  WhatsNewData.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Foundation

public struct WhatsNewData: Sendable {
    public let title: String
    public let items: [WhatsNewItem]

    public init(title: String, items: [WhatsNewItem]) {
        self.title = title
        self.items = items
    }

    public static func currentWhatsNew() -> WhatsNewData {
        WhatsNewData(
            title: "What's New in Hackers 6.0",
            items: [
                WhatsNewItem(
                    title: "Find your way around",
                    subtitle: "Tap the profile button for Settings, your posts and replies.",
                    systemImage: "square.grid.2x2"
                ),
                WhatsNewItem(
                    title: "Browsing history",
                    subtitle: "Find stories you’ve opened in History and stories you’ve saved in Bookmarks.",
                    systemImage: "clock"
                ),
                WhatsNewItem(
                    title: "Feed filters",
                    subtitle: "Tap Filters in Feed to hide phrases or domains. You can hide read posts in Settings.",
                    systemImage: "line.3.horizontal.decrease.circle"
                ),
                WhatsNewItem(
                    title: "Best over time",
                    subtitle: "Tap the Best title and choose Range to see top stories by day, week, month or year.",
                    systemImage: "calendar"
                ),
                WhatsNewItem(
                    title: "Reader mode",
                    subtitle: "In Embedded Browser, tap Reader to hide menus and sidebars. Tap again to go back.",
                    systemImage: "doc.plaintext"
                ),
                WhatsNewItem(
                    title: "Safari beside the feed",
                    subtitle: "In-App Browser follows Safari’s Adaptive Dark Mode setting on iOS 27.3 and later.",
                    systemImage: "safari"
                ),
                WhatsNewItem(
                    title: "Keep your place on iPhone Duo",
                    subtitle: "Fold or unfold your phone and carry on reading where you left off.",
                    systemImage: "rectangle.split.2x1"
                )
            ]
        )
    }
}
