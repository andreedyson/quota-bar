import Foundation

public struct ParsedUsage: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var remaining: Double?
        public var resetsAt: Date?
        public init(remaining: Double? = nil, resetsAt: Date? = nil) {
            self.remaining = remaining
            self.resetsAt = resetsAt
        }
    }

    public var session: Window?
    public var weekly: Window?
    public var ticketCount: Int?
    public var ticketExpiresAt: Date?

    public var isEmpty: Bool {
        session == nil && weekly == nil && ticketCount == nil && ticketExpiresAt == nil
    }

    public subscript(kind: WindowKind) -> Window? {
        get { kind == .session ? session : weekly }
        set { if kind == .session { session = newValue } else { weekly = newValue } }
    }
}

/// Turns messy pasted usage text into numbers.
///
/// `39% used` is stored as 61% remaining. `39% left` and a bare `39%` are stored as 39% remaining.
public enum UsageParser {
    private struct Hit<Value> { var at: Int; var value: Value }

    /// `fallback` is the window a lone, unlabelled number belongs to.
    public static func parse(
        _ raw: String, fallback: WindowKind = .session, now: Date, calendar: Calendar = .current
    ) -> ParsedUsage {
        var result = ParsedUsage()
        let source = raw.lowercased() as NSString
        // Matched parts are blanked out so `resets in 5h` is never read as the 5h label.
        let text = NSMutableString(string: source)

        func each(_ pattern: String, _ body: (NSTextCheckingResult) -> Void) {
            let snapshot = text.copy() as! NSString
            let range = NSRange(location: 0, length: snapshot.length)
            for match in Scanner.regex(pattern).matches(in: snapshot as String, range: range) { body(match) }
        }
        func blank(_ range: NSRange) {
            text.replaceCharacters(in: range, with: String(repeating: " ", count: range.length))
        }
        func time(from position: Int) -> (Date, Int)? {
            ResetTimeParser.match(in: text.copy() as! NSString, at: position, now: now, calendar: calendar)
        }

        // Tickets first: "2 banked resets" also contains the word "resets".
        each(#"(\d{1,2})\s*x?\s*(?:banked(?:\s+resets?)?(?:\s+tickets?)?|reset\s+tickets?|tickets?)(?![a-z])"#) { match in
            if result.ticketCount == nil { result.ticketCount = Int(source.substring(with: match.range(at: 1))) }
            blank(match.range)
        }
        each(#"expir(?:es|e|ing|y|ation)\b[\s:]*(?:(?:in|at|on)\b)?\s*"#) { match in
            let start = NSMaxRange(match.range)
            guard let (date, end) = time(from: start) else { return }
            if result.ticketExpiresAt == nil { result.ticketExpiresAt = date }
            blank(NSRange(location: match.range.location, length: end - match.range.location))
        }

        var resets: [Hit<Date>] = []
        each(#"\b(?:resets?|resetting|refresh(?:es)?|renews?)\b[\s:]*(?:(?:in|at|on|dalam)\b)?[\s:]*"#) { match in
            let start = NSMaxRange(match.range)
            guard let (date, end) = time(from: start) else { return }
            resets.append(Hit(at: match.range.location, value: date))
            blank(NSRange(location: match.range.location, length: end - match.range.location))
        }

        var labels: [Hit<WindowKind>] = []
        let sessionLabel = #"\b5\s*-?\s*(?:hours?|hrs?|hr|jam|h)\b(?!\s*\d+\s*m)|\bsession\b"#
        let weeklyLabel = #"\bweekly\b|\bweek\b|\b7\s*-?\s*(?:days?|d)\b(?!\s*\d+\s*h)|\b1\s*w\b"#
        for (pattern, kind) in [(sessionLabel, WindowKind.session), (weeklyLabel, .weekly)] {
            each(pattern) { match in
                labels.append(Hit(at: match.range.location, value: kind))
                blank(match.range)
            }
        }
        labels.sort { $0.at < $1.at }

        // Loose durations such as "39% 5h 2h 15m left".
        if resets.isEmpty {
            each(#"(?<![\d.])\d+(?:\.\d+)?\s*(?:d|h|m|days?|hours?|hrs?|mins?|minutes?)(?![a-z])"#) { match in
                guard !text.substring(with: match.range).trimmingCharacters(in: .whitespaces).isEmpty,
                      let (date, end) = time(from: match.range.location) else { return }
                resets.append(Hit(at: match.range.location, value: date))
                blank(NSRange(location: match.range.location, length: end - match.range.location))
            }
        }

        var percents: [Hit<Double>] = []
        let usedWord = #"used|consumed|spent|terpakai"#
        let leftWord = #"left|remaining|remain|available|free|sisa"#
        var claimed = 0
        each(#"(?:\b("# + usedWord + "|" + leftWord + #")\b[\s:]*)?(?<![\d.])(\d{1,3}(?:\.\d+)?)\s*%(?:[^,;\n%|\d]*?\b("# + usedWord + "|" + leftWord + #")\b)?"#) { match in
            guard let value = Double(source.substring(with: match.range(at: 2))), value <= 100 else { return }
            let before = match.range(at: 1), after = match.range(at: 3)
            var word: String?
            if after.location != NSNotFound {
                word = source.substring(with: after)
            } else if before.location != NSNotFound, before.location >= claimed {
                word = source.substring(with: before)
            }
            claimed = NSMaxRange(match.range)
            let isUsed = word.map { usedWord.split(separator: "|").map(String.init).contains($0) } ?? false
            percents.append(Hit(at: match.range(at: 2).location, value: isUsed ? 100 - value : value))
        }

        // "5h: 39%" puts the label first, "39% 5h" puts it last.
        let labelFirst = (labels.first?.at ?? .max) < (percents.first?.at ?? .max)
        func owner(of position: Int, preferNext: Bool) -> WindowKind? {
            let previous = labels.last { $0.at < position }?.value
            let next = labels.first { $0.at > position }?.value
            return preferNext ? next ?? previous : previous ?? next
        }
        func unlabelled(_ index: Int) -> WindowKind? {
            index == 0 ? fallback : index == 1 && fallback == .session ? .weekly : nil
        }
        func store(_ kind: WindowKind?, _ edit: (inout ParsedUsage.Window) -> Void) {
            guard let kind else { return }
            var window = result[kind] ?? .init()
            edit(&window)
            result[kind] = window
        }

        // First value wins: later ones are per-model sub-limits.
        for (index, hit) in percents.enumerated() {
            let kind = labels.isEmpty ? unlabelled(index) : owner(of: hit.at, preferNext: !labelFirst)
            store(kind) { if $0.remaining == nil { $0.remaining = hit.value } }
        }
        for (index, hit) in resets.enumerated() {
            let kind: WindowKind?
            if !labels.isEmpty {
                kind = owner(of: hit.at, preferNext: false)
            } else if hit.value.timeIntervalSince(now) > WindowKind.session.duration {
                kind = .weekly
            } else {
                kind = unlabelled(index)
            }
            store(kind) { if $0.resetsAt == nil { $0.resetsAt = hit.value } }
        }
        return result
    }
}
