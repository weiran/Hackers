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
        let browserControls = WhatsNewItem(
            title: "Browser Controls",
            subtitle: "Bottom browser controls return on standard iPhones. Use Reader in the in-app browser.",
            systemImage: "safari",
        )

        let comments = WhatsNewItem(
            title: "More Reliable Comments",
            subtitle: "Open comment threads reliably and retry a failed load from the same screen.",
            systemImage: "bubble.left.and.bubble.right",
        )

        let duoSupport = WhatsNewItem(
            title: "iPhone Duo Support",
            subtitle: "Support for iPhone Duo’s distinctive design.",
            systemImage: "rectangle.split.2x1",
        )

        let usernames = WhatsNewItem(
            title: "Usernames Restored",
            subtitle: "Usernames appear again on posts and comments.",
            systemImage: "person.crop.circle",
        )

        return WhatsNewData(
            title: "What's New in Hackers 5.6",
            items: [browserControls, comments, duoSupport, usernames],
        )
    }
}
