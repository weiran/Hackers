import Foundation

public enum BestRange: String, CaseIterable, Sendable, Hashable {
    case `default`
    case day
    case week
    case month
    case year

    public var hackerNewsHours: Int? {
        switch self {
        case .day: 24
        case .week: 168
        default: nil
        }
    }

    public var searchDateRange: SearchDateRange? {
        switch self {
        case .month: .pastMonth
        case .year: .pastYear
        default: nil
        }
    }
}
