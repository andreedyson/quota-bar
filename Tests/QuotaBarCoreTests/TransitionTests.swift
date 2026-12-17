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

    @Test func powerGuard() {
        let low = Battery(percent: 19, isPluggedIn: false, isCharging: false)
        #expect(PowerGuard.risk(isAwake: false, thermal: .critical, battery: low) == nil)
        #expect(PowerGuard.risk(isAwake: true, thermal: .serious, battery: low) == .heat(.serious))
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: low) == .lowBattery(19))
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: Battery(percent: 5, isPluggedIn: true, isCharging: true)) == nil)
        #expect(PowerGuard.sleepDisabled(inPmsetOutput: "System-wide:\n SleepDisabled\t\t1\n") == true)
        #expect(PowerGuard.sleepDisabled(inPmsetOutput: " SleepDisabled 0") == false)
        #expect(PowerGuard.sleepDisabled(inPmsetOutput: "sleep 1") == nil)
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
}
