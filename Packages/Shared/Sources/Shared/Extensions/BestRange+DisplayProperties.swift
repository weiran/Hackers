import Domain

public extension BestRange {
    static var pickerOrder: [BestRange] {
        [.day, .default, .week, .month, .year]
    }

    var displayName: String {
        switch self {
        case .default: "2 days"
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

public extension PostType {
    func displayName(forBestRange bestRange: BestRange) -> String {
        self == .best ? "\(displayName) · \(bestRange.displayName)" : displayName
    }
}
