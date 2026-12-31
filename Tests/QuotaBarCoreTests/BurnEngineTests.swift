import Foundation
import Testing
@testable import QuotaBarCore

@Suite struct BurnEngineTests {
    @Test func expiringTicketBeatsClosingWindow() {
        let a = provider("A", session: (80, 20 * 60), weekly: (80, 3 * day))
        let b = provider("B", session: (80, 4 * hour), weekly: (80, 3 * day), tickets: [10 * day, 3 * hour])
        let pick = BurnEngine.recommend([a, b], now: now)
        #expect(pick.kind == .useTicket)
        #expect(pick.providerID == b.id)
        #expect(pick.badge == "3h left")
        #expect(pick.deadline == now + 3 * hour)
    }

    @Test func soonestTicketWins() {
        let a = provider("A", session: (50, hour), tickets: [8 * hour])
        let b = provider("B", session: (50, hour), tickets: [2 * hour])
        #expect(BurnEngine.recommend([a, b], now: now).providerID == b.id)
    }

    @Test func ticketIsPointlessWithoutWeeklyBudget() {
        let a = provider("A", session: (0, hour), weekly: (0, 2 * day), tickets: [2 * hour])
        #expect(BurnEngine.recommend([a], now: now).kind == .wait)
    }

    @Test func closingWindowBeatsHealthyBudget() {
        let a = provider("A", session: (61, 42 * 60), weekly: (50, 3 * day))
        let b = provider("B", session: (100, nil), weekly: (100, 5 * day))
        let pick = BurnEngine.recommend([b, a], now: now)
        #expect(pick.kind == .burnWindow(.session))
        #expect(pick.sentence == "Burn A, 61% resets soon")
        #expect(pick.badge == "42m")
    }

    @Test func almostEmptyClosingWindowIsNotUrgent() {
        let a = provider("A", session: (5, 42 * 60), weekly: (50, 3 * day))
        #expect(BurnEngine.recommend([a], now: now).kind == .useHealthy)
    }

    @Test func weeklyClosingSoon() {
        let a = provider("A", weekly: (40, 10 * hour))
        let b = provider("B", weekly: (90, 6 * day))
        let pick = BurnEngine.recommend([a, b], now: now)
        #expect(pick.kind == .burnWindow(.weekly))
        #expect(pick.providerID == a.id)
    }

    @Test func healthyPrefersProviderAheadOfPace() {
        // A has more left in absolute terms but its week has just started.
        let a = provider("A", session: (100, nil), weekly: (75, 6.5 * day))
        let b = provider("B", session: (100, nil), weekly: (70, 2 * day))
        #expect(BurnEngine.recommend([a, b], now: now).providerID == b.id)
        #expect(BurnEngine.verdict(for: b, now: now) == .ready)
    }

    @Test func savedProviderIsStillUsedWhenAlone() {
        let a = provider("A", session: (100, nil), weekly: (10, 4 * day))
        let pick = BurnEngine.recommend([a], now: now)
        #expect(pick.kind == .useHealthy)
        #expect(pick.sentence.hasPrefix("Go easy"))
    }

    @Test func weeklyOnlyPickUsesItsOwnReset() {
        let other = provider("Claude", session: (20, hour))
        for reset: TimeInterval? in [3 * day, nil] {
            let pro = provider("Codex", weekly: (80, reset))
            let pick = BurnEngine.recommend([other, pro], pinnedID: pro.id, now: now)
            #expect(pick.deadline == reset.map { now + $0 })
        }
    }

    @Test func waitsForEveryBlockingWindow() {
        let both = provider("Both", session: (0, 3 * hour), weekly: (0, hour))
        #expect(BurnEngine.backAt(both, now: now) == now + 3 * hour)
        let unknown = provider("Unknown", session: (0, nil), weekly: (0, hour))
        #expect(BurnEngine.backAt(unknown, now: now) == nil)
    }

    @Test func waitsForWhoeverReturnsFirst() {
        let a = provider("A", session: (0, 3 * hour), weekly: (50, 3 * day))
        let b = provider("B", session: (0, 80 * 60), weekly: (50, 3 * day))
        let c = provider("C", session: (0, 10 * 60), weekly: (0, 3 * day))
        let pick = BurnEngine.recommend([a, b, c], now: now)
        #expect(pick.kind == .wait)
        #expect(pick.providerID == b.id)
        #expect(pick.badge == "1h 20m")
    }

    @Test func finishedWindowCountsAsFull() {
        let a = provider("A", session: (0, -60), weekly: (50, 3 * day))
        #expect(BurnEngine.verdict(for: a, now: now) == .ready)
        #expect(BurnEngine.recommend([a], now: now).kind == .useHealthy)
    }

    @Test func pinBeatsTheAutomaticPick() {
        let a = provider("A", session: (78, 3.5 * hour), weekly: (31, 5.8 * day))
        let b = provider("B", session: (90, 3 * hour), weekly: (90, 3 * day))
        #expect(BurnEngine.recommend([a, b], now: now).providerID == b.id)
        let pick = BurnEngine.recommend([a, b], pinnedID: a.id, now: now)
        #expect(pick.providerID == a.id)
        #expect(pick.isPinned)
        #expect(pick.sentence == "Using A")
        #expect(AppState(providers: [b, a], pinnedID: a.id).visibleProviders.map(\.id) == [a.id, b.id])
    }

    @Test func usedUpPinStaysAndHiddenPinIsSkipped() {
        var a = provider("A", session: (0, 80 * 60), weekly: (50, 3 * day))
        let b = provider("B", session: (90, 3 * hour), weekly: (90, 3 * day))
        let pick = BurnEngine.recommend([a, b], pinnedID: a.id, now: now)
        #expect(pick.kind == .wait)
        #expect(pick.providerID == a.id)
        #expect(pick.badge == "Back in 1h 20m")
        a.isEnabled = false
        #expect(BurnEngine.recommend([a, b], pinnedID: a.id, now: now).providerID == b.id)
    }

    @Test func stateWithoutAPinStillLoads() throws {
        let old = try JSONEncoder().encode(AppState.defaults)
        #expect(!String(decoding: old, as: UTF8.self).contains("pinnedID"))
        #expect(try JSONDecoder().decode(AppState.self, from: old).pinnedID == nil)
    }

    @Test func ignoresDisabledAndUntouched() {
        var off = provider("Off", session: (90, 10 * 60))
        off.isEnabled = false
        #expect(BurnEngine.recommend([off] + AppState.defaults.providers, now: now).kind == .setUp)
        #expect(BurnEngine.recommend([], now: now).kind == .setUp)
    }
}
