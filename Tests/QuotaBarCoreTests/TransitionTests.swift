import Foundation
import Testing
@testable import QuotaBarCore

@Suite struct TransitionTests {
    @Test func windowResetsExactlyAtZero() {
        let window = QuotaWindow(remaining: 12, resetsAt: now)
        #expect(!window.hasReset(at: now - 1))
        #expect(window.effectiveRemaining(at: now - 1) == 12)
        #expect(window.hasReset(at: now))
        #expect(window.effectiveRemaining(at: now) == 100)
        #expect(window.timeLeft(at: now) == nil)
    }

    @Test func refreshSessionWaitsForNextStart() {
        var p = provider("A", session: (5, -10))
        p.refresh(.session, now: now)
        #expect(p.session == QuotaWindow(remaining: 100, resetsAt: nil))
    }

    @Test func refreshWeeklyKeepsItsSchedule() {
        var p = provider("A", weekly: (5, -8 * day))
        p.refresh(.weekly, now: now)
        #expect(p.weekly == QuotaWindow(remaining: 100, resetsAt: now + 6 * day))
    }

    @Test func startSessionKeepsPercentOfALiveWindow() {
        var p = provider("A", session: (40, hour))
        p.startSession(now: now)
        #expect(p.session == QuotaWindow(remaining: 40, resetsAt: now + 5 * hour))

        var finished = provider("B", session: (40, -1))
        finished.startSession(now: now)
        #expect(finished.session?.remaining == 100)
    }

    @Test func popSpendsSoonestTicket() {
        var p = provider("A", session: (3, 2 * hour), weekly: (50, 3 * day), tickets: [nil, 9 * day, 2 * day])
        let popped = p.popTicket(now: now); #expect(popped)
        #expect(p.tickets.map(\.expiresAt) == [nil, now + 9 * day])
        #expect(p.session == QuotaWindow(remaining: 100, resetsAt: now + 5 * hour))
        #expect(p.weekly?.remaining == 50)
    }

    @Test func popWithoutUsableTicketChangesNothing() {
        var p = provider("A", session: (3, 2 * hour), tickets: [-1])
        let popped = p.popTicket(now: now); #expect(!popped)
        #expect(p.session?.remaining == 3)
        #expect(p.tickets.isEmpty)
    }

    @Test func popOnWeeklyOnlyProvider() {
        var p = provider("A", weekly: (3, day), tickets: [nil])
        let popped = p.popTicket(now: now); #expect(popped)
        #expect(p.weekly == QuotaWindow(remaining: 100, resetsAt: now + 7 * day))
    }

    @Test func nudgeClampsAndStartsFromEffectiveValue() {
        var p = provider("A", session: (5, hour))
        p.nudge(-10, for: .session, now: now)
        #expect(p.session?.remaining == 0)
        var finished = provider("B", session: (5, -1))
        finished.nudge(-10, for: .session, now: now)
        #expect(finished.session == QuotaWindow(remaining: 90, resetsAt: nil))
    }

    @Test func countdownText() {
        #expect(TimeText.countdown(0) == "0:00")
        #expect(TimeText.countdown(-5) == "0:00")
        #expect(TimeText.countdown(65) == "1:05")
        #expect(TimeText.countdown(2 * hour + 14 * 60 + 9) == "2:14:09")
        #expect(TimeText.countdown(3 * day + 16 * hour + 300) == "3d 16h 05m")
        #expect(TimeText.compact(58 * 60 + 30) == "58m")
        #expect(TimeText.compact(30) == "<1m")
        #expect(TimeText.compact(3 * day) == "3d")
    }

    @Test func clockText() {
        func clock(_ date: Date, _ locale: String = "en_GB") -> String {
            TimeText.clock(date, now: now, calendar: calendar, locale: Locale(identifier: locale))
                .replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(clock(date(2026, 12, 17, 14, 2)) == "14:02")
        #expect(clock(date(2026, 12, 18, 1, 30)) == "Fri 01:30")
        #expect(clock(date(2026, 12, 20, 9, 12)) == "Sun 09:12")
        #expect(clock(date(2026, 12, 24, 10, 0)) == "Thu 10:00")
        #expect(clock(date(2026, 12, 20, 16, 5), "en_US") == "Sun 4:05 PM")
    }

    @Test func powerGuard() {
        let low = Battery(percent: 19, isPluggedIn: false, isCharging: false)
        #expect(PowerGuard.risk(isAwake: false, thermal: .critical, battery: low) == nil)
        #expect(PowerGuard.risk(isAwake: true, thermal: .serious, battery: low) == .heat(.serious))
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: low) == .lowBattery(19))
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: Battery(percent: 5, isPluggedIn: true, isCharging: true)) == nil)
    }

    @Test func stateSurvivesSaveAndBadFileIsKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = StateFile(directory: dir)
        #expect(file.load().providers.map(\.name) == ["Claude", "Codex", "Antigravity"])
        let state = AppState(providers: [provider("A", session: (40, hour), tickets: [day, nil])])
        try file.save(state)
        #expect(file.load() == state)
        try Data("{oops".utf8).write(to: file.url)
        #expect(file.load().providers.count == 3)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("state.unreadable") })
    }

    @Test func reorderingMovesOneProviderIntoAnothersPlace() {
        let rows = ["A", "B", "C"].map { provider($0) }
        var state = AppState(providers: rows)
        state.moveProvider(rows[0].id, to: rows[2].id)
        #expect(state.providers.map(\.name) == ["B", "C", "A"])
        state.moveProvider(rows[0].id, to: rows[1].id)
        #expect(state.providers.map(\.name) == ["A", "B", "C"])

        let middles = zip(rows, [50.0, 150, 250]).map { (id: $0.id, y: $1) }
        func target(_ row: Int, _ y: Double) -> UUID? { Reorder.target(dragging: rows[row].id, pointerY: y, middles: middles) }
        #expect(target(0, 260) == rows[2].id)
        #expect(target(0, 160) == rows[1].id)
        #expect(target(2, 40) == rows[0].id)
        #expect(target(1, 160) == nil)
    }

    @Test func unknownDisplayChoiceFallsBack() throws {
        let json = #"{"placement":"desktop","shortcut":"fn","blursAccountEmail":false}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.placement == .notch)
        #expect(settings.shortcut == .controlOptionQ)
        #expect(!settings.blursAccountEmail)
    }

    @Test func stateFromOlderVersionKeepsItsSettings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = StateFile(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = #"{"providers":[],"settings":{"showsTimerInMenuBar":false,"notificationsEnabled":true,"autoDisablesSoftAwake":true}}"#
        try Data(old.utf8).write(to: file.url)

        var state = file.load()
        #expect(state.providers.isEmpty)
        #expect(!state.settings.showsTimerInMenuBar)
        #expect(state.settings.notificationsEnabled)
        #expect(state.settings.autoDisablesSoftAwake)
        #expect(state.settings.blursAccountEmail)

        state.settings.blursAccountEmail = false
        try file.save(state)
        #expect(file.load() == state)
    }
}
