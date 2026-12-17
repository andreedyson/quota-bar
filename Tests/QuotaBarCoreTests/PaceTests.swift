import Foundation
import Testing
@testable import QuotaBarCore

@Suite struct PaceTests {
    @Test func tooFastSession() throws {
        // 2h in, 60% used: 30% an hour, empty in 1h 20m, reset in 3h.
        let pace = try #require(provider("A", session: (40, 3 * hour)).pace(.session, now: now))
        #expect(abs(pace.rate - 30) < 0.01)
        #expect(abs(pace.emptyAt.timeIntervalSince(now) - 80 * 60) < 1)
        #expect(pace.isTooFast)
        #expect(pace.leftover == 0)
        #expect(pace.warning(now: now - 1) == "Slow down: 5h runs out in 1h 20m. Aim for 13% an hour.")
    }

    @Test func comfortableSession() throws {
        // 4h in, 40% used: 10% an hour, 50% left over.
        let p = provider("A", session: (60, hour), weekly: (90, 6 * day))
        let pace = try #require(p.pace(.session, now: now))
        #expect(!pace.isTooFast)
        #expect(abs(pace.leftover - 50) < 0.01)
        #expect(pace.summary(now: now) == "5h: using 10% an hour, lasts until the reset")
        #expect(p.paceWarning(now: now) == nil)
    }

    @Test func weeklyRunsOut() throws {
        // 4 days in, 80% used: 20% a day, empty in 1 day, reset in 3.
        let p = provider("A", session: (90, 4 * hour), weekly: (20, 3 * day))
        let pace = try #require(p.paceWarning(now: now))
        #expect(pace.kind == .weekly)
        #expect(pace.warning(now: now - 1) == "Slow down: week runs out in 1d. Aim for 6% a day.")
    }

    @Test func oneBusyDayIsNotAWarning() throws {
        // 22% on the first day would not last the week, but six days remain to even out.
        let early = provider("A", weekly: (78, 6.1 * day))
        #expect(try #require(early.pace(.weekly, now: now)).emptyAt < now + 6.1 * day)
        #expect(early.paceWarning(now: now) == nil)
        #expect(BurnEngine.verdict(for: early, now: now) == .ready)
        // Half the week's quota in a day is.
        #expect(provider("B", weekly: (50, 6.1 * day)).paceWarning(now: now) != nil)
    }

    @Test func evenPaceMark() {
        #expect(QuotaWindow(remaining: 10, resetsAt: now + 2.5 * hour).evenPace(.session, at: now) == 50)
        #expect(QuotaWindow(remaining: 10, resetsAt: now + 7 * day).evenPace(.weekly, at: now) == 100)
        #expect(QuotaWindow(remaining: 10, resetsAt: now + 8 * day).evenPace(.weekly, at: now) == 100)
        #expect(QuotaWindow(remaining: 10, resetsAt: now).evenPace(.session, at: now) == nil)
        #expect(QuotaWindow(remaining: 10).evenPace(.session, at: now) == nil)
    }

    @Test func showsTheWorseWindow() {
        // 5h runs out half an hour early, the week almost two days early.
        let p = provider("A", session: (77, 3.97 * hour), weekly: (18, 2.86 * day))
        #expect(p.pace(.session, now: now)?.isTooFast == true)
        #expect(p.paceWarning(now: now)?.kind == .weekly)
    }

    @Test func staysQuietWithoutEnoughToGoOn() {
        #expect(provider("A", session: (50, nil)).pace(.session, now: now) == nil)
        #expect(provider("A", session: (50, -1)).pace(.session, now: now) == nil)
        #expect(provider("A", session: (80, 5 * hour - 600)).pace(.session, now: now) == nil)
        #expect(provider("A", session: (97, 2 * hour)).pace(.session, now: now) == nil)
        #expect(provider("A", session: (0, 2 * hour)).pace(.session, now: now) == nil)
        #expect(provider("A", weekly: (85, 6.8 * day)).pace(.weekly, now: now) == nil)
    }

    @Test func oldReadingDoesNotLookSlower() throws {
        var p = provider("A", session: (40, 3 * hour))
        let before = try #require(p.pace(.session, now: now))
        let later = try #require(p.pace(.session, now: now + hour))
        #expect(before == later)
        p.updatedAt = nil
        #expect(p.pace(.session, now: now) == nil)
    }

    @Test func neverBurnAndSlowDownTogether() {
        // On course to finish the window just in time: nothing to burn, nothing to slow down.
        let even = provider("A", session: (28, 78 * 60), weekly: (60, 3 * day))
        #expect(BurnEngine.recommend([even], now: now).kind == .useHealthy)
        #expect(even.paceWarning(now: now) == nil)
        // Gone half an hour early.
        var fast = provider("A", session: (20, 85 * 60), weekly: (60, 3 * day))
        #expect(BurnEngine.recommend([fast], now: now).sentence.hasPrefix("Go easy"))
        let calm = provider("C", session: (30, nil), weekly: (55, 3 * day))
        #expect(BurnEngine.recommend([fast, calm], now: now).providerID == calm.id)
        fast.tickets = [ResetTicket(expiresAt: now + 2 * hour)]
        #expect(fast.paceWarning(now: now) == nil)
        // Plenty left in the window, but the week cannot afford it.
        let week = provider("B", session: (60, hour), weekly: (20, 3 * day))
        #expect(week.paceWarning(now: now)?.kind == .weekly)
        #expect(BurnEngine.verdict(for: week, now: now) == .save)
        #expect(BurnEngine.recommend([week], now: now).kind == .useHealthy)
    }

    @Test func busiestAppAddsUpHelpers() {
        let output = """
         42.8 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
         20.0 /Applications/T3 Code (Nightly).app/Contents/MacOS/T3 Code (Nightly)
         15.1 /Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper
         15.2 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
         99.0 /Applications/QuotaBar.app/Contents/MacOS/QuotaBar
        """
        let app = BusyApp.busiest(inPsOutput: output, excluding: "QuotaBar")
        #expect(app?.name == "Google Chrome")
        #expect(abs((app?.cpu ?? 0) - 30.3) < 0.01)
        #expect(BusyApp.busiest(inPsOutput: "", excluding: "QuotaBar") == nil)
    }

    @Test func healthNotesOnlyWhenNeeded() {
        let app = BusyApp(name: "Chrome", cpu: 45)
        #expect(MacHealth.notes(thermal: .nominal, busiest: app, isMemoryCritical: false, freeDiskBytes: 16_000_000_000).isEmpty)
        #expect(MacHealth.notes(thermal: .fair, busiest: app, isMemoryCritical: true, freeDiskBytes: 6_500_000_000)
            == ["Chrome is using 45% CPU", "Memory is full", "6\u{00A0}GB\u{00A0}disk\u{00A0}left"])
    }

    @Test func temperatures() {
        #expect(MacHealth.chipTemperature([-22, 47, 51, 900]) == 51)
        #expect(MacHealth.chipTemperature([-22]) == nil)
        #expect(MacHealth.batteryTemperature([34, 36]) == 35)
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: nil, batteryTemperature: 45.2) == .hotBattery(45))
        #expect(PowerGuard.risk(isAwake: true, thermal: .fair, battery: nil, batteryTemperature: 44.9) == nil)
        #expect(PowerGuard.risk(isAwake: false, thermal: .fair, battery: nil, batteryTemperature: 60) == nil)
    }
}
