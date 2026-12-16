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
                "Safari Reader",
                "Use Reader in the in-app browser on supported sites.",
                "doc.plaintext"
            ),
            (
                "Adaptive Dark Mode",
                "The in-app browser supports Safari’s Adaptive Dark Mode in narrow windows on iOS 27.3 or later.",
                "moon"
            ),
            (
                "Browser Controls",
                "Browser controls are back at the bottom on most iPhones.",
                "safari"
            ),
            (
                "Comments",
                "You can now retry without leaving the discussion.",
                "bubble.left.and.bubble.right"
            ),
        ]

        #expect(data.title == "What's New in Hackers 5.6.5")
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
