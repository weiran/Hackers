import Domain

public extension BestRange {
    var displayName: String {
        switch self {
        case .default: "Default"
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}
