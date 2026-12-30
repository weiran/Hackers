import Domain
@testable import Shared
import Testing

@Suite("Best range display properties")
struct BestRangeDisplayPropertiesTests {
    @Test("Best ranges use Last wording in picker order")
    func rangeNamesUseLastWording() {
        #expect(BestRange.default.displayName == "Last 2 days")
        #expect(
            BestRange.pickerOrder.map(\.displayName)
                == ["Last day", "Last 2 days", "Last week", "Last month", "Last year"]
        )
    }

    @Test("Best uses its range as a navigation subtitle")
    func bestUsesRangeSubtitle() {
        #expect(PostType.best.subtitle(forBestRange: .default) == "Last 2 days")
        #expect(PostType.best.subtitle(forBestRange: .day) == "Last day")
        #expect(PostType.best.subtitle(forBestRange: .week) == "Last week")
        #expect(PostType.best.subtitle(forBestRange: .month) == "Last month")
        #expect(PostType.best.subtitle(forBestRange: .year) == "Last year")
        #expect(PostType.news.subtitle(forBestRange: .default) == nil)
    }
}
