import Domain
@testable import Shared
import Testing

@Suite("Best range display properties")
struct BestRangeDisplayPropertiesTests {
    @Test("Default range uses the 48-hour duration name in picker order")
    func defaultRangeUsesTwoDays() {
        #expect(BestRange.default.displayName == "2 days")
        #expect(BestRange.pickerOrder.map(\.displayName) == ["Day", "2 days", "Week", "Month", "Year"])
    }

    @Test("Best feed title includes the active range")
    func bestFeedTitleIncludesRange() {
        #expect(PostType.best.displayName(forBestRange: .default) == "Best · 2 days")
        #expect(PostType.best.displayName(forBestRange: .day) == "Best · Day")
        #expect(PostType.best.displayName(forBestRange: .week) == "Best · Week")
        #expect(PostType.best.displayName(forBestRange: .month) == "Best · Month")
        #expect(PostType.best.displayName(forBestRange: .year) == "Best · Year")
        #expect(PostType.news.displayName(forBestRange: .default) == "Top")
    }
}
