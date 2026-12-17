import Foundation

public enum TimeText {
    /// Ticking countdown: `3d 16h 05m`, `2:14:09`, `14:09`, `0:00`.
    public static func countdown(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        let (d, h, m, s) = (total / 86400, total / 3600 % 24, total / 60 % 60, total % 60)
        if d > 0 { return String(format: "%dd %dh %02dm", d, h, m) }
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// Compact, two units at most: `3d 16h`, `2h 14m`, `58m`, `<1m`.
    public static func compact(_ interval: TimeInterval) -> String {
        let minutes = Int(max(0, interval) / 60)
        let (d, h, m) = (minutes / 1440, minutes / 60 % 24, minutes % 60)
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return m > 0 ? "\(m)m" : "<1m"
    }

    /// Clock time in the user's 12 or 24-hour style, with the weekday unless it is today: `14:02`, `Sun 09:12`.
    /// A weekday matching today's means next week.
    public static func clock(
        _ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(style.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return time }
        style = style.weekday(.abbreviated)
        return "\(date.formatted(style)) \(time)"
    }
}

/// Small anchored scanner over lowercased text, shared by both parsers.
struct Scanner {
    let text: NSString
    var position: Int

    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func regex(_ pattern: String) -> NSRegularExpression {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[pattern] { return hit }
        let made = try! NSRegularExpression(pattern: pattern)
        cache[pattern] = made
        return made
    }

    /// Match `pattern` exactly at the current position and move past it.
    mutating func take(_ pattern: String) -> [String?]? {
        let range = NSRange(location: position, length: text.length - position)
        let options: NSRegularExpression.MatchingOptions = [.anchored, .withTransparentBounds]
        guard let match = Self.regex(pattern).firstMatch(in: text as String, options: options, range: range)
        else { return nil }
        position = NSMaxRange(match.range)
        return (0..<match.numberOfRanges).map {
            let r = match.range(at: $0)
            return r.location == NSNotFound ? nil : text.substring(with: r)
        }
    }
}

/// Reads `5h`, `2h 30m`, `3d 16h`, `14:30`, `3pm`, `Thu 9:00 AM`, `Dec 20 at 4pm`, `2026-12-20 14:00`.
public enum ResetTimeParser {
    public static func parse(_ raw: String, now: Date, calendar: Calendar = .current) -> Date? {
        let text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) as NSString
        guard let (date, end) = match(in: text, at: 0, now: now, calendar: calendar), end == text.length
        else { return nil }
        return date
    }

    static func match(in text: NSString, at start: Int, now: Date, calendar: Calendar) -> (Date, Int)? {
        var scanner = Scanner(text: text, position: start)
        _ = scanner.take(#"\s*(?:in|dalam)\s+"#)
        if let seconds = duration(&scanner) { return (now + seconds, scanner.position) }
        scanner.position = start
        guard let date = moment(&scanner, now: now, calendar: calendar), date > now else { return nil }
        return (date, scanner.position)
    }

    private static let units: [(pattern: String, seconds: Double)] = [
        ("weeks?|wks?|w", 604800),
        ("days?|hari|d", 86400),
        ("hours?|hrs?|jam|h", 3600),
        ("minutes?|mins?|menit|m", 60),
        ("seconds?|secs?|s", 1),
    ]

    /// Units must get smaller, so `2h 15m 5h` stops before the stray `5h`.
    static func duration(_ scanner: inout Scanner) -> TimeInterval? {
        var total = 0.0, found = false
        for unit in units {
            let separator = found ? #"\s*(?:and\s+)?"# : #"\s*"#
            if let hit = scanner.take(separator + #"(\d{1,5}(?:\.\d+)?)\s*(?:"# + unit.pattern + ")(?![a-z])"),
               let value = hit[1].flatMap(Double.init) {
                total += value * unit.seconds
                found = true
            }
        }
        return found && total > 0 ? total : nil
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    private static func moment(_ scanner: inout Scanner, now: Date, calendar: Calendar) -> Date? {
        let month = "(" + months.joined(separator: "|") + ")[a-z]*\\.?"
        var day: DateComponents?, hasYear = false, weekday: Int?, dayOffset: Int?, time: (Int, Int)?

        while true {
            let checkpoint = scanner.position
            _ = scanner.take(#"[\s,]*(?:(?:at|on|by|t)\b\s*|t(?=\d))?"#)
            let hasDay = day != nil || weekday != nil || dayOffset != nil

            if !hasDay, let m = scanner.take(#"(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#) {
                day = DateComponents(year: Int(m[1]!), month: Int(m[2]!), day: Int(m[3]!))
                hasYear = true
            } else if !hasDay, let m = scanner.take(month + #"\s+(\d{1,2})(?:st|nd|rd|th)?(?![\d:%])(?:,?\s+(\d{4})(?!\d))?"#) {
                day = DateComponents(year: m[3].flatMap(Int.init), month: months.firstIndex(of: m[1]!)! + 1, day: Int(m[2]!))
                hasYear = m[3] != nil
            } else if !hasDay, let m = scanner.take(#"(\d{1,2})(?:st|nd|rd|th)?\s+"# + month + #"(?![a-z])(?:,?\s+(\d{4})(?!\d))?"#) {
                day = DateComponents(year: m[3].flatMap(Int.init), month: months.firstIndex(of: m[2]!)! + 1, day: Int(m[1]!))
                hasYear = m[3] != nil
            } else if !hasDay, let m = scanner.take(#"(today|tonight|tomorrow|tmr)(?![a-z])"#) {
                dayOffset = m[1]!.hasPrefix("tom") || m[1] == "tmr" ? 1 : 0
            } else if !hasDay, let m = scanner.take("(" + weekdays.joined(separator: "|") + ")(?:day|sday|nesday|rsday|urday|s|rs|r)?(?![a-z])") {
                weekday = weekdays.firstIndex(of: m[1]!)! + 1
            } else if time == nil, let m = scanner.take(#"(\d{1,2})(?:[:.](\d{2}))?(?::\d{2})?\s*([ap])\.?m\.?(?![a-z])"#),
                      let hour = Int(m[1]!), (1...12).contains(hour) {
                time = (hour % 12 + (m[3] == "p" ? 12 : 0), Int(m[2] ?? "0")!)
            } else if time == nil, let m = scanner.take(#"(\d{1,2}):(\d{2})(?::\d{2})?(?![\d%])"#) {
                time = (Int(m[1]!)!, Int(m[2]!)!)
            } else {
                scanner.position = checkpoint
                break
            }
        }

        if let time, time.0 > 23 || time.1 > 59 { return nil }
        // A date without a time means "some time that day": use the end of it.
        let (hour, minute) = time ?? (23, 59)
        func at(_ date: Date) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date)
        }

        if var parts = day {
            let currentYear = calendar.component(.year, from: now)
            if !hasYear { parts.year = currentYear }
            parts.hour = hour
            parts.minute = minute
            guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
            if hasYear || date > now { return date }
            parts.year = currentYear + 1
            return calendar.date(from: parts)
        }
        if let weekday {
            let ahead = (weekday - calendar.component(.weekday, from: now) + 7) % 7
            guard let base = calendar.date(byAdding: .day, value: ahead, to: now), let date = at(base) else { return nil }
            return date > now ? date : calendar.date(byAdding: .day, value: 7, to: date)
        }
        if let dayOffset {
            return calendar.date(byAdding: .day, value: dayOffset, to: now).flatMap(at)
        }
        guard time != nil, let date = at(now) else { return nil }
        return date > now ? date : calendar.date(byAdding: .day, value: 1, to: date)
    }
}
