import Foundation

enum TimeZoneConversion {
    private static let aliases = [
        "et": "America/New_York", "new york": "America/New_York",
        "ct": "America/Chicago", "chicago": "America/Chicago",
        "mt": "America/Denver", "denver": "America/Denver",
        "pt": "America/Los_Angeles", "los angeles": "America/Los_Angeles",
        "london": "Europe/London", "paris": "Europe/Paris",
        "tokyo": "Asia/Tokyo", "sydney": "Australia/Sydney",
    ]

    private static let identifiers = Dictionary(
        TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.map { ($0.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
    )

    private static func zone(_ name: String, local: TimeZone) -> TimeZone? {
        switch name {
        case "local": return local
        case "utc", "gmt": return TimeZone(secondsFromGMT: 0)
        default:
            guard let id = aliases[name] ?? identifiers[name] else { return nil }
            return TimeZone(identifier: id)
        }
    }

    static func evaluate(_ input: String, now: Date, localTimeZone: TimeZone) -> String? {
        let words = input.lowercased().split(whereSeparator: \.isWhitespace)
        guard let separator = words.lastIndex(where: { $0 == "in" || $0 == "to" }),
              let destination = zone(words[(separator + 1)...].joined(separator: " "), local: localTimeZone)
        else { return nil }
        let source = words[..<separator].joined(separator: " ")
        if source == "now" {
            guard words[separator] == "in" else { return nil }
            return render(now, in: destination)
        }
        guard let instant = clock(source, now: now, local: localTimeZone) else { return nil }
        return render(instant, in: destination)
    }

    private static func clock(_ text: String, now: Date, local: TimeZone) -> Date? {
        let pattern = /([0-9]{1,2})(?::([0-9]{2}))?(?: *(am|pm))?(?: (.+))?/
        guard let match = text.wholeMatch(of: pattern),
              var hour = Int(match.1), let minute = Int(match.2 ?? "0"), minute < 60,
              let source = zone(String(match.4 ?? "local"), local: local) else { return nil }
        if let period = match.3 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (period == "pm" ? 12 : 0)
        } else {
            guard match.2 != nil, hour < 24 else { return nil }
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = source
        let start = calendar.startOfDay(for: now)
        let time = DateComponents(hour: hour, minute: minute, second: 0)
        guard let instant = calendar.nextDate(
            after: start.addingTimeInterval(-1), matching: time,
            matchingPolicy: .strict, repeatedTimePolicy: .first
        ), calendar.isDate(instant, inSameDayAs: now),
           calendar.dateComponents([.hour, .minute, .second], from: instant) == time
        else { return nil }
        return instant
    }

    private static func render(_ instant: Date, in zone: TimeZone) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: instant)
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              let hour = parts.hour, let minute = parts.minute else { return nil }
        let text = String(format: "%04d-%02d-%02d %02d:%02d UTC", year, month, day, hour, minute)
        let offset = zone.secondsFromGMT(for: instant)
        guard offset != 0 else { return text }
        return text + (offset < 0 ? "-" : "+") + String(format: "%02d:%02d", abs(offset) / 3600, abs(offset) / 60 % 60)
    }
}
