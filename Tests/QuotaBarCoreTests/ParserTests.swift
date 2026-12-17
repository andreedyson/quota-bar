import Foundation
import Testing
@testable import QuotaBarCore

private let durationCases: [(String, TimeInterval)] = [
    ("5h", 5 * hour), ("2h 30m", 2.5 * hour), ("2h30m", 2.5 * hour), ("3d 16h", 3 * day + 16 * hour),
    ("in 45 min", 0.75 * hour), ("1.5h", 1.5 * hour), ("2 hours and 5 minutes", 2 * hour + 300),
    ("2 jam 15 menit", 2.25 * hour), ("1w", 7 * day),
]

private let exactCases: [(String, Date)] = [
    ("14:30", date(2026, 12, 17, 14, 30)), ("9:15", date(2026, 12, 18, 9, 15)),
    ("3pm", date(2026, 12, 17, 15)), ("12am", date(2026, 12, 18)),
    ("tomorrow 9am", date(2026, 12, 18, 9)), ("Thu 9:00 AM", date(2026, 12, 24, 9)),
    ("Saturday 4:30 pm", date(2026, 12, 19, 16, 30)), ("Dec 20 at 4pm", date(2026, 12, 20, 16)),
    ("20 Dec 14:00", date(2026, 12, 20, 14)), ("09:12 on 20 Dec", date(2026, 12, 20, 9, 12)),
    ("Jan 3", date(2027, 1, 3, 23, 59)), ("2026-12-20 14:00", date(2026, 12, 20, 14)),
    ("2026-12-20T14:00", date(2026, 12, 20, 14)),
]

@Suite struct ParserTests {
    func parse(_ text: String, fallback: WindowKind = .session) -> ParsedUsage {
        UsageParser.parse(text, fallback: fallback, now: now, calendar: calendar)
    }

    @Test(arguments: durationCases)
    func durations(text: String, seconds: TimeInterval) {
        #expect(ResetTimeParser.parse(text, now: now, calendar: calendar) == now + seconds)
    }

    @Test(arguments: exactCases)
    func exactTimes(text: String, expected: Date) {
        #expect(ResetTimeParser.parse(text, now: now, calendar: calendar) == expected)
    }

    @Test(arguments: ["", "soon", "90", "0m", "25:00", "Feb 31", "2020-01-01", "5h banana", "13pm"])
    func rejects(text: String) {
        #expect(ResetTimeParser.parse(text, now: now, calendar: calendar) == nil)
    }

    @Test func messyExample() {
        let u = parse("39% 5h resets in 2h 15m, 14% weekly resets in 3d 4h")
        #expect(u.session == .init(remaining: 39, resetsAt: now + 2.25 * hour))
        #expect(u.weekly == .init(remaining: 14, resetsAt: now + 3 * day + 4 * hour))
        #expect(u.ticketCount == nil)
    }

    @Test func labelFirst() {
        let u = parse("5h: 39% (2h 15m), weekly: 14% (3d 4h)")
        #expect(u.session == .init(remaining: 39, resetsAt: now + 2.25 * hour))
        #expect(u.weekly == .init(remaining: 14, resetsAt: now + 3 * day + 4 * hour))
    }

    @Test func usedIsInverted() {
        #expect(parse("5h 39% used").session?.remaining == 61)
        #expect(parse("5h used: 39%").session?.remaining == 61)
        #expect(parse("39% 5h used").session?.remaining == 61)
        #expect(parse("5h 39% left").session?.remaining == 39)
        #expect(parse("5h 39%").session?.remaining == 39)
    }

    @Test func claudeUsageScreen() {
        let u = parse("""
        Current session
        ███████ 39% used
        Resets 3pm (Asia/Jakarta)

        Current week (all models)
        ██ 14% used
        Resets Dec 20 at 4pm (Asia/Jakarta)

        Current week (Sonnet only)
        2% used
        """)
        #expect(u.session == .init(remaining: 61, resetsAt: date(2026, 12, 17, 15)))
        #expect(u.weekly == .init(remaining: 86, resetsAt: date(2026, 12, 20, 16)))
    }

    @Test func codexStatus() {
        let u = parse("""
        5h limit:     [████████░░░░] 61% left (resets 14:02)
        Weekly limit: [███████░░░░░] 75% left (resets 09:12 on 20 Dec)
        """)
        #expect(u.session == .init(remaining: 61, resetsAt: date(2026, 12, 17, 14, 2)))
        #expect(u.weekly == .init(remaining: 75, resetsAt: date(2026, 12, 20, 9, 12)))
    }

    @Test func tickets() {
        let u = parse("5h 20% resets in 5h, 2 banked resets expire in 3d")
        #expect(u.session == .init(remaining: 20, resetsAt: now + 5 * hour))
        #expect(u.weekly == nil)
        #expect(u.ticketCount == 2)
        #expect(u.ticketExpiresAt == now + 3 * day)
    }

    @Test func unlabelled() {
        #expect(parse("40% resets in 2h").session == .init(remaining: 40, resetsAt: now + 2 * hour))
        #expect(parse("40%", fallback: .weekly).weekly?.remaining == 40)
        let both = parse("40% 80%")
        #expect(both.session?.remaining == 40)
        #expect(both.weekly?.remaining == 80)
    }

    @Test func garbage() {
        #expect(parse("hello there").isEmpty)
        #expect(parse("").isEmpty)
        #expect(parse("999% 🎟").isEmpty)
    }

    @Test func applyOnlyTouchesWhatWasPasted() {
        var p = provider("A", session: (90, hour), weekly: (70, 2 * day), tickets: [day])
        p.apply(parse("5h 39%"), now: now)
        #expect(p.session == QuotaWindow(remaining: 39, resetsAt: now + hour))
        #expect(p.weekly?.remaining == 70)
        #expect(p.tickets.count == 1)
    }
}
