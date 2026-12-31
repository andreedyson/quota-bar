import Foundation
import Testing
@testable import QuotaBarCore

@Suite struct LiveUsageTests {
    func claudeReply(_ text: String) throws -> Data { try JSONEncoder().encode(["result": text]) }

    @Test func claude() throws {
        let usage = try LiveUsageParser.claude(claudeReply("""
        You are currently using your subscription to power your Claude Code usage

        Current session: 52% used · 4h 27m of 5h · resets Dec 17 at 12pm (Asia/Jakarta)
        Current week (all models): 19% used · day 1 of 7 · resets Dec 23 at 3pm (Asia/Jakarta)

        Last 24h · 369 requests · 11 sessions
          75%  Start fresh when you switch tasks
        """), now: now)
        #expect(usage.session == QuotaWindow(remaining: 48, resetsAt: date(2026, 12, 17, 12)))
        #expect(usage.weekly == QuotaWindow(remaining: 81, resetsAt: date(2026, 12, 23, 15)))
        #expect(usage.ticketExpiries == nil)
    }

    @Test func claudeWithoutResetOrWithAPassedOne() throws {
        let usage = try LiveUsageParser.claude(claudeReply("""
        Current session: 0% used
        Current week (all models): 19% used · resets Dec 17 at 10:59am (Asia/Jakarta)
        """), now: now)
        #expect(usage.session == QuotaWindow(remaining: 100))
        #expect(usage.weekly == QuotaWindow(remaining: 81))
    }

    @Test func claudeDetectsAccountWindowsOnEveryRefresh() throws {
        let weekly = "Current week (all models): 19% used · resets Dec 23 at 3pm (Asia/Jakarta)"
        var p = provider("Claude Max", session: (20, hour))
        for line in ["", "Current session: Unlimited · 20% used elsewhere",
                     "Current session: 10% used · 1h of 8h", "Current session: 120% used"] {
            p.apply(try LiveUsageParser.claude(claudeReply(line + "\n" + weekly), now: now), now: now)
            #expect(p.session == nil)
            #expect(BurnEngine.recommend([p], now: now).deadline == date(2026, 12, 23, 15))
        }
        let active = "  Current session: 10% used · 3h of 5h · resets Dec 17 at 1pm (Asia/Jakarta)"
        p.apply(try LiveUsageParser.claude(claudeReply(active + "\n" + weekly), now: now), now: now)
        #expect(p.session == QuotaWindow(remaining: 90, resetsAt: now + 2 * hour))
        p.apply(try LiveUsageParser.claude(claudeReply(weekly), now: now), now: now)
        #expect(p.session == nil)
    }

    @Test func claudeRejectsImplausibleSessionTimers() throws {
        for reset in ["Dec 17 at 5pm (Asia/Jakarta)", "Dec 17 at 12pm (Invalid/Zone)"] {
            let data = try claudeReply("Current session: 10% used · resets " + reset)
            #expect(try LiveUsageParser.claude(data, now: now).session == QuotaWindow(remaining: 90))
        }
    }

    @Test func claudeSignedOut() throws {
        let data = try claudeReply("Estimated cost: $0.0000")
        #expect(throws: LiveUsageError.noUsage) { try LiveUsageParser.claude(data, now: now) }
        #expect(throws: LiveUsageError.failed) { try LiveUsageParser.claude(Data("oops".utf8), now: now) }
    }

    @Test func codex() throws {
        let usage = try LiveUsageParser.codex(Data("""
        {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":39,"windowDurationMins":300,"resetsAt":1797500000},
        "secondary":{"usedPercent":27,"windowDurationMins":10080,"resetsAt":1798000000}},
        "rateLimitResetCredits":{"availableCount":1,"credits":[{"status":"available","expiresAt":1798300000},
        {"status":"redeemed","expiresAt":1798400000}]}}}
        """.utf8))
        #expect(usage.session == QuotaWindow(remaining: 61, resetsAt: Date(timeIntervalSince1970: 1797500000)))
        #expect(usage.weekly?.remaining == 73)
        #expect(usage.ticketExpiries == [Date(timeIntervalSince1970: 1798300000)])
    }

    @Test func codexWeeklyOnlyPlanAndError() throws {
        let usage = try LiveUsageParser.codex(Data(
            #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080}}}}"#.utf8))
        #expect(usage.session == nil)
        #expect(usage.weekly?.remaining == 95)
        #expect(throws: LiveUsageError.noUsage) {
            try LiveUsageParser.codex(Data(#"{"id":2,"error":{"code":1,"message":"x"}}"#.utf8))
        }
    }

    @Test func weeklyOnlyPlansIgnorePhantomSessions() throws {
        for plan in ["prolite", "pro", "promax", "business_premium"] {
            let reading = try LiveUsageParser.codex(Data("""
            {"result":{"rateLimits":{"planType":"\(plan)","primary":{"usedPercent":1,"windowDurationMins":300}},
            "rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":3,"windowDurationMins":300,"resetsAt":1797500000},
            "secondary":{"usedPercent":35,"windowDurationMins":10080}}}}}
            """.utf8))
            var p = provider("Codex", session: (95, hour))
            p.apply(reading, now: now)
            #expect(p.session == nil)
            #expect(p.weekly?.remaining == 65)
        }
    }

    @Test func codexDoesNotGuessMissingOrDailyDuration() throws {
        for duration in ["null", "1440", "0"] {
            let reading = try LiveUsageParser.codex(Data("""
            {"result":{"rateLimits":{"primary":{"usedPercent":1,"windowDurationMins":\(duration)},
            "secondary":{"usedPercent":5,"windowDurationMins":10080}}}}
            """.utf8))
            #expect(reading.session == nil)
            #expect(reading.weekly?.remaining == 95)
        }
    }

    @Test func antigravityUsesTheGeminiGroup() throws {
        let usage = try LiveUsageParser.antigravity(Data("""
        {"command":{"data":{"groups":[
        {"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":1}]},
        {"name":"Gemini Models","buckets":[
        {"window":"weekly","remaining_fraction":0.208,"reset_time":"2026-12-20T01:31:22Z"},
        {"window":"5h","reset_time":"2026-12-17T08:53:50Z"}]}]}}}
        """.utf8))
        #expect(usage.weekly == QuotaWindow(remaining: 21, resetsAt: date(2026, 12, 20, 8, 31) + 22))
        #expect(usage.session?.remaining == 0)
    }

    @Test func antigravityAccountComesFromTheLog() {
        let log = """
        W1219 08:48:23.264086 98 cache.go:303] You are not logged into Antigravity.
        I1219 08:48:23.358294 1 server_oauth.go:385] applyAuthResult: email=ada.l+x@example.com, authMethod=consumer, quotaProject=
        """
        #expect(LiveUsageParser.antigravityAccount(log: log) == "ada.l+x@example.com")
        #expect(LiveUsageParser.antigravityAccount(log: "applyAuthResult: email=, authMethod=consumer") == nil)
    }

    @Test func applyKeepsKnownTicketsAndManualOnes() {
        var p = provider("A", session: (5, hour), tickets: [day, 2 * day])
        let kept = p.tickets[0].id
        p.apply(LiveUsage(session: QuotaWindow(remaining: 50), ticketExpiries: [now + day]), now: now)
        #expect(p.tickets.map(\.id) == [kept])
        p.apply(LiveUsage(session: QuotaWindow(remaining: 40)), now: now)
        #expect(p.tickets.map(\.id) == [kept])
        #expect(p.session?.remaining == 40)
    }
}
