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
        let reader = WhatsNewItem(
            title: "Safari Reader",
            subtitle: "Use Reader in the in-app browser on supported sites.",
            systemImage: "doc.plaintext",
        )

        let darkMode = WhatsNewItem(
            title: "Adaptive Dark Mode",
            subtitle: "The in-app browser supports Safari’s Adaptive Dark Mode in narrow windows on iOS 27.3 or later.",
            systemImage: "moon",
        )

        let browserControls = WhatsNewItem(
            title: "Browser Controls",
            subtitle: "Browser controls are back at the bottom on most iPhones.",
            systemImage: "safari",
        )

        let comments = WhatsNewItem(
            title: "Comments",
            subtitle: "You can now retry without leaving the discussion.",
            systemImage: "bubble.left.and.bubble.right",
        )

        return WhatsNewData(
            title: "What's New in Hackers 5.6.5",
            items: [reader, darkMode, browserControls, comments],
        )
    }
}
