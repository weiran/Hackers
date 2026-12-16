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

        #expect(data.title == "What's New in Hackers 5.6.5")
        #expect(data.items.count == 1)
        #expect(data.items.first?.title == "Hackers now supports Safari’s Adaptive Dark Mode on iOS 27.3+.")
        #expect(data.items.first?.systemImage == "moon")
        #expect(data.items.first?.subtitle == """
        Hackers → Settings → Open Links Using → In-App Browser
        Settings → Apps → Safari → Adaptive Dark Mode → On
        """)
    }
}
