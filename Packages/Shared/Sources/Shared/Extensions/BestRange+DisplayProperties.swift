import Domain

public extension BestRange {
    static var pickerOrder: [BestRange] {
        [.day, .default, .week, .month, .year]
    }

    var displayName: String {
        switch self {
        case .default: "Last 2 days"
        case .day: "Last day"
        case .week: "Last week"
        case .month: "Last month"
        case .year: "Last year"
        }
    }
}

public extension PostType {
    func subtitle(forBestRange bestRange: BestRange) -> String? {
        self == .best ? bestRange.displayName : nil
    }
}
