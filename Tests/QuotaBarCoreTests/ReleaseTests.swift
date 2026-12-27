import Foundation
import Testing
@testable import QuotaBarCore

@Suite struct ReleaseTests {
    @Test func legacySettingsKeepHiddenValues() throws {
        let json = #"{"showsTimerInMenuBar":false,"showsPercentInMenuBar":false,"diskWarningGB":-1}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.notchDetail == .none)
        #expect(settings.menuMetric == .none)
        #expect(settings.notchMetric == .quota)
        #expect(settings.diskWarningGB == 10)
        #expect(!settings.autoUpdates)
        #expect(!settings.quotaWidget)
        #expect(!settings.presenting)
    }

    @Test func metricsUseDeltasAndSkipDisconnectedInterfaces() {
        let a = CPUTicks(busy: 200, idle: 800)
        #expect(a.fraction(since: nil) == nil)
        #expect(CPUTicks(busy: 220, idle: 880).fraction(since: a) == 0.2)
        #expect(CPUTicks(busy: 20, idle: 88).fraction(since: a) == nil)
        var before = NetworkSample(time: 12)
        before.interfaces = ["en0": (900, 300), "en1": (9000, 3000)]
        var after = NetworkSample(time: 14)
        after.interfaces = ["en0": (1100, 320), "en2": (99000, 400)]
        #expect(after.rate(since: before)?.down == 100)
        #expect(after.rate(since: before)?.up == 10)
        after.time = 100
        #expect(after.rate(since: before) == nil)
        #expect(Capacity(total: 0, used: 1) == nil)
        #expect(Capacity(total: 100, used: 107)?.free == 0)
    }

    @Test func appHelpersAndCLIs() throws {
        let rows = ProcessUsage.parse("""
            20,1 64 /Applications/Code Editor.app/Contents/MacOS/Code
            30.0 128 /Applications/Code Editor.app/Helpers/Helper.app/Code
            99.0 512 /usr/local/bin/node
            malformed
            """)
        #expect(rows.count == 2)
        let editor = try #require(rows.first)
        #expect(editor.name == "Code Editor")
        #expect(editor.bytes == 192 * 1024)
        #expect(editor.cpu == 50.1)
        #expect(rows.last?.name == "node")
    }

    @Test func developerStorageIgnoresSymlinksAndNestedModules() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let projects = home.appendingPathComponent("Projects")
        let modules = projects.appendingPathComponent("app/node_modules/pkg/node_modules")
        let docker = home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms")
        for folder in [modules, docker] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 8192).write(to: folder.appendingPathComponent("data"))
        }
        try fm.createSymbolicLink(at: projects.appendingPathComponent("link"), withDestinationURL: projects)
        var result = DeveloperStorage()
        try result.scan(home: home, projects: projects)
        #expect(!result.incomplete)
        #expect(result.items.count == 2)
        #expect(result.items.allSatisfy { $0.bytes > 0 })
        #expect(fm.fileExists(atPath: modules.path))
    }

    @Test func lowAlertsArePerWindowAndOnlyOnCrossing() {
        let before = provider("A", session: (55, hour), weekly: (40, day))
        var p = before
        p.setRemaining(9, for: .session, now: now)
        p.setRemaining(20, for: .weekly, now: now)
        #expect(p.crossedLevels(since: before, now: now) == [.session, .weekly])
        #expect(p.crossedLevels(since: p, now: now).isEmpty)
        p.alertLevels = [50]
        #expect(p.crossedLevels(since: before, now: now) == [.session])
        p.alertLevels = []
        #expect(p.crossedLevels(since: before, now: now).isEmpty)
        p.alertLevels = [10]
        p.isEnabled = false
        #expect(p.crossedLevels(since: before, now: now).isEmpty)
        p.isEnabled = true
        p.source = .codex
        #expect(p.crossedLevels(since: before, now: now).isEmpty)
    }

    @Test func refillWaitsForAllLimits() {
        #expect(provider("A", session: (0, hour), weekly: (0, day)).availableAgain(now: now) == now + day)
        #expect(provider("A", session: (0, hour), weekly: (0, nil)).availableAgain(now: now) == nil)
        #expect(provider("A", session: (20, hour)).availableAgain(now: now) == nil)
        #expect(provider("A", session: (0, -hour)).availableAgain(now: now) == nil)
    }

    @Test func codingAndUsageDaysAcrossReset() throws {
        var p = provider("A", session: (40, hour), weekly: (82, day))
        p.codingSession = CodingSession(start: now)
        let old = p
        p.setRemaining(20, for: .session, now: now + 60)
        p.setRemaining(79, for: .weekly, now: now + 60)
        p.record(since: old, now: now + 60, calendar: calendar)
        let second = p
        p.setRemaining(94, for: .session, now: now + 2 * hour)
        p.record(since: second, now: now + 2 * hour, calendar: calendar)
        #expect(p.codingSession?.usage.session == 26)
        #expect(p.codingSession?.usage.plan == 3)
        #expect(p.buckets(weekly: false, now: now, calendar: calendar).last?.usage.session == 26)
        #expect(p.buckets(weekly: true, now: now, calendar: calendar).last?.usage.plan == 3)
        #expect(p.activeDays(now: now, calendar: calendar) == 1)
        p.codingSession?.end = now + 3 * hour
        let previous = p
        p.setRemaining(44, for: .session, now: now + day)
        p.record(since: previous, now: now + day, calendar: calendar)
        #expect(p.codingSession?.usage.session == 26)
        #expect(p.activeDays(now: now + day, calendar: calendar) == 2)
        p.monthlyUSD = 19.99
        p.alertLevels = [50]
        let encoded = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(Provider.self, from: encoded) == p)
    }

    @Test func midnightBelongsToOneDayAndOneWeek() throws {
        var p = provider("A", session: (100, nil))
        let boundary = try #require(calendar.dateInterval(of: .weekOfYear, for: now)?.start)
        var before = UsageDay(date: boundary - day)
        before.usage.session = 7
        var after = UsageDay(date: boundary)
        after.usage.session = 19
        p.history = [before, after]
        for weekly in [true, false] {
            let buckets = p.buckets(weekly: weekly, now: boundary + hour, calendar: calendar)
            #expect(buckets.map { $0.usage.session } == [0, 0, 0, 0, 0, 7, 19])
        }
    }

    @Test func firstReadingAndOldDays() {
        var p = AppState.defaults.providers[0]
        let initial = p
        p.setRemaining(2, for: .session, now: now)
        p.record(since: initial, now: now, calendar: calendar)
        #expect(p.activeDays(now: now, calendar: calendar) == 0)
        #expect(p.crossedLevels(since: initial, now: now).isEmpty)
        let before = p
        p.setRemaining(1, for: .session, now: now + 90 * day)
        p.record(since: before, now: now + 90 * day, calendar: calendar)
        #expect(p.history?.count == 1)
    }

    @Test func providerImports() {
        #expect(UsagePreset.cursor.parse("$8.50 / $20 used", now: now).weekly?.remaining == 57.5)
        #expect(UsagePreset.copilot.parse("120 of 300 used", now: now).weekly?.remaining == 60)
        #expect(UsagePreset.gemini.parse("72% remaining", now: now).weekly?.remaining == 72)
        #expect(UsagePreset.gemini.parse("7/10 left", now: now).weekly?.remaining == 70)
        #expect(UsagePreset.cursor.parse("5/0", now: now).isEmpty)
        #expect(UsagePreset.cursor.parse("12/17/2026 · 35% used", now: now).weekly?.remaining == 65)
        var p = provider("Cursor", weekly: (70, 5 * day))
        p.preset = .cursor
        #expect(p.label(.weekly) == "Month")
        #expect(p.nextPlanReset(after: now, calendar: calendar) == date(2027, 1, 17, 11))
        #expect(p.pace(.weekly, now: now) == nil)
        p.preset = .gemini
        #expect(p.nextPlanReset(after: now, calendar: calendar) == now + day)
    }

    @Test func releaseMetadata() throws {
        let cask = """
        cask "quotabar" do
          version "1.12.0"
          sha256 "\(String(repeating: "a", count: 64))"
        end
        """
        let release = try #require(Release(cask: cask))
        #expect(release.isNewer(than: "1.2.0"))
        #expect(!release.isNewer(than: "1.12.0"))
        #expect(!release.isNewer(than: "2.0.0"))
        #expect(Release(cask: cask.replacingOccurrences(of: "1.12.0", with: "../latest")) == nil)
        #expect(Release(cask: cask.replacingOccurrences(of: "aa", with: "")) == nil)
    }
}
