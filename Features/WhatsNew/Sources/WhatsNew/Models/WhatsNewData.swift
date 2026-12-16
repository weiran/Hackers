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
        let darkMode = WhatsNewItem(
            title: "Hackers now supports Safari’s Adaptive Dark Mode on iOS 27.3+.",
            subtitle: """
            Hackers → Settings → Open Links Using → In-App Browser
            Settings → Apps → Safari → Adaptive Dark Mode → On
            """,
            systemImage: "moon",
        )

        return WhatsNewData(
            title: "What's New in Hackers 5.6.5",
            items: [darkMode],
        )
    }
}
