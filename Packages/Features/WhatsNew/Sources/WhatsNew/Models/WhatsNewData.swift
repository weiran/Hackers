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
