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

        #expect(data.title == "What's New in Hackers 5.7")
        #expect(data.items.map(\.title) == [
            "Public profiles", "Replies", "Home Screen widgets", "Pool and author search",
            "Tap to Open", "Browser gestures", "Reading discussions"
        ])
        #expect(data.items.allSatisfy { !$0.subtitle.isEmpty && !$0.systemImage.isEmpty })
    }
}
