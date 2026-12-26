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
            title: "What's New in Hackers 5.7",
            items: [
                WhatsNewItem(
                    title: "Public profiles",
                    subtitle: "Tap a name in a discussion or choose View Profile on a story to see posts and comments.",
                    systemImage: "person.crop.circle"
                ),
                WhatsNewItem(
                    title: "Replies",
                    subtitle: "Sign in and open My Profile to read replies. A badge shows how many you haven’t read.",
                    systemImage: "bubble.left.and.bubble.right"
                ),
                WhatsNewItem(
                    title: "Home Screen widgets",
                    subtitle: "Add Stories for your favourite feed or Bookmarks for stories you’ve saved.",
                    systemImage: "rectangle.grid.2x2"
                ),
                WhatsNewItem(
                    title: "Pool and author search",
                    subtitle: "Choose Pool in the feed menu, or filter search results by username.",
                    systemImage: "magnifyingglass"
                ),
                WhatsNewItem(
                    title: "Tap to Open",
                    subtitle: "Choose Article in Settings to open stories directly. Tap the count for comments.",
                    systemImage: "hand.tap"
                ),
                WhatsNewItem(
                    title: "Browser gestures",
                    subtitle: "In Embedded Browser, swipe from the left edge to go back or the right to go forward.",
                    systemImage: "arrow.left.arrow.right"
                ),
                WhatsNewItem(
                    title: "Reading discussions",
                    subtitle: "Threads stay collapsed when you return. See story ages and follow links in text posts.",
                    systemImage: "text.bubble"
                )
            ]
        )
    }
}
