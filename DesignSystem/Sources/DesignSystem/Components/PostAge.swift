import Foundation

@MainActor
struct PostAge {
    let label: String
    var short: String { abbreviatedAge(label) }

    // Match the English relative text supplied by Hacker News.
    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    init?(_ raw: String, now: Date = .now) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = value.split(separator: " ").first else { return nil }

        // Feed titles contain UTC ISO time, sometimes followed by Unix seconds.
        // Threads and search results already supply relative text.
        if first.prefix(4).allSatisfy(\.isNumber), first.contains("-") {
            let format = Date.ISO8601FormatStyle().year().month().day().time(includingFractionalSeconds: false)
            guard let date = try? format.parse(String(first)) else { return nil }
            label = Self.formatter.localizedString(for: min(date, now), relativeTo: now)
        } else {
            label = value
        }
    }
}

public func abbreviatedAge(_ age: String) -> String {
    let parts = age.split(separator: " ")
    guard parts.count >= 2, let value = Int(parts[0]) else { return age }
    switch parts[1].lowercased() {
    case "second", "seconds": return "\(value)s"
    case "minute", "minutes": return "\(value)m"
    case "hour", "hours": return "\(value)h"
    case "day", "days": return "\(value)d"
    case "week", "weeks": return "\(value)w"
    // Capital M tells months apart from minutes.
    case "month", "months": return "\(value)M"
    case "year", "years": return "\(value)y"
    default: return age
    }
}
