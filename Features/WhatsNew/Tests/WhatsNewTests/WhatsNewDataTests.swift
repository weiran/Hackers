//
//  WhatsNewDataTests.swift
//  WhatsNewTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

@testable import WhatsNew
import Testing

struct WhatsNewDataTests {
    @Test("Current whats new data contains expected items")
    func currentWhatsNewData() {
        let data = WhatsNewData.currentWhatsNew()

        let expectedItems: [(title: String, subtitle: String, systemImage: String)] = [
            (
                "Browser Controls",
                "Bottom browser controls return on standard iPhones. Use Reader in the in-app browser.",
                "safari"
            ),
            (
                "More Reliable Comments",
                "Open comment threads reliably and retry a failed load from the same screen.",
                "bubble.left.and.bubble.right"
            ),
            (
                "iPhone Duo Support",
                "Support for iPhone Duo’s distinctive design.",
                "rectangle.split.2x1"
            ),
            (
                "Usernames Restored",
                "Usernames appear again on posts and comments.",
                "person.crop.circle"
            ),
        ]

        #expect(data.title == "What's New in Hackers 5.6")
        #expect(data.items.count == expectedItems.count)

        for expected in expectedItems {
            #expect(data.items.contains {
                $0.title == expected.title &&
                    $0.subtitle == expected.subtitle &&
                    $0.systemImage == expected.systemImage
            })
        }
    }
}
