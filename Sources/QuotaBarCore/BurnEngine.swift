import Foundation

public struct Recommendation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A banked reset is about to expire.
        case useTicket
        /// Quota in a closing window is about to be lost.
        case burnWindow(WindowKind)
        /// Nothing is urgent; this one has the healthiest budget.
        case useHealthy
        /// Everything is used up.
        case wait
        /// No usage has been entered yet.
        case setUp
    }

    public var kind: Kind
    public var providerID: UUID?
    public var sentence: String
    public var badge: String
    /// The moment the recommendation is about. Drives the menu bar timer.
    public var deadline: Date?
    public var score: Double
    /// The user pinned this provider, so it was not compared with the others.
    public var isPinned = false
}

public enum Verdict: Equatable, Sendable {
    case unknown, ready, save, out
}

public enum BurnEngine {
    public static let ticketHorizon: TimeInterval = 24 * 3600
    public static let sessionHorizon: TimeInterval = 90 * 60
    public static let weeklyHorizon: TimeInterval = 24 * 3600
    static let emptyThreshold = 2.0
    static let lowWeekly = 15.0

    private static func planHorizon(_ provider: Provider) -> TimeInterval {
        provider.preset == .gemini ? 3 * 3600 : weeklyHorizon
    }

    /// Weekly percent left minus the percent of the week left. Negative means burning too fast.
    public static func weeklySurplus(_ provider: Provider, now: Date) -> Double? {
        guard provider.preset == nil, let weekly = provider.weekly, let left = weekly.timeLeft(at: now) else { return nil }
        return weekly.remaining - min(1, left / WindowKind.weekly.duration) * 100
    }

    public static func verdict(for provider: Provider, now: Date) -> Verdict {
        guard provider.updatedAt != nil else { return .unknown }
        let weekly = provider.weekly?.effectiveRemaining(at: now)
        let session = provider.session?.effectiveRemaining(at: now)
        if let weekly, weekly <= emptyThreshold { return .out }
        if let session, session <= emptyThreshold { return .out }
        // Close to the weekly reset there is nothing left to save for.
        if let left = provider.weekly?.timeLeft(at: now), left <= planHorizon(provider) { return .ready }
        if let weekly, weekly < lowWeekly { return .save }
        if provider.pace(.weekly, now: now)?.isTooFast == true { return .save }
        return .ready
    }

    /// The week is used up, so whatever the 5-hour window shows cannot be spent.
    public static func isWeekUsedUp(_ provider: Provider, now: Date) -> Bool {
        (provider.weekly?.effectiveRemaining(at: now) ?? 100) <= emptyThreshold
    }

    /// Every actionable option, most urgent first.
    public static func rank(_ providers: [Provider], now: Date) -> [Recommendation] {
        providers
            .filter { $0.isEnabled && $0.updatedAt != nil }
            .compactMap { option(for: $0, now: now) }
            .sorted { $0.score > $1.score }
    }

    /// A pinned provider always wins, even when used up. A hidden or untouched one is skipped.
    public static func recommend(_ providers: [Provider], pinnedID: UUID? = nil, now: Date) -> Recommendation {
        if let pinned = providers.first(where: { $0.id == pinnedID && $0.isEnabled && $0.updatedAt != nil }) {
            return pinnedOption(for: pinned, now: now)
        }
        if let best = rank(providers, now: now).first { return best }
        let known = providers.filter { $0.isEnabled && $0.updatedAt != nil }
        guard !known.isEmpty else {
            return Recommendation(
                kind: .setUp, sentence: "Add your usage to get a pick", badge: "Set up", score: 0)
        }
        let next = known
            .compactMap { p in backAt(p, now: now).map { (p, $0) } }
            .min { $0.1 < $1.1 }
        guard let (provider, date) = next else {
            return Recommendation(kind: .wait, sentence: "Everything is used up", badge: "No timers", score: 0)
        }
        return Recommendation(
            kind: .wait, providerID: provider.id, sentence: "Take a break, \(provider.name) is back first",
            badge: TimeText.compact(date.timeIntervalSince(now)), deadline: date, score: 0)
    }

    private static func pinnedOption(for provider: Provider, now: Date) -> Recommendation {
        guard var pick = option(for: provider, now: now) else {
            let back = backAt(provider, now: now)
            return Recommendation(
                kind: .wait, providerID: provider.id, sentence: "\(provider.name) is used up",
                badge: back.map { "Back in \(TimeText.compact($0.timeIntervalSince(now)))" } ?? "No timer",
                deadline: back, score: 0, isPinned: true)
        }
        // "Most room" and "all you have" compare providers, which a pin does not.
        if pick.kind == .useHealthy { pick.sentence = "Using \(provider.name)" }
        pick.isPinned = true
        return pick
    }

    private static func option(for provider: Provider, now: Date) -> Recommendation? {
        let weekly = provider.weekly?.effectiveRemaining(at: now)
        // A full 5-hour window is useless without weekly budget behind it.
        let weeklyIsOut = (weekly ?? 100) <= emptyThreshold
        let ticketHelps = provider.session == nil || !weeklyIsOut

        if ticketHelps,
           let expiry = provider.tickets.compactMap(\.expiresAt).filter({ $0 > now }).min(),
           expiry.timeIntervalSince(now) <= ticketHorizon {
            let left = expiry.timeIntervalSince(now)
            return Recommendation(
                kind: .useTicket, providerID: provider.id,
                sentence: "Use \(provider.name)'s banked reset",
                badge: "\(TimeText.compact(left)) left", deadline: expiry,
                score: 3000 + 100 * (1 - left / ticketHorizon))
        }
        if verdict(for: provider, now: now) == .out { return nil }

        // "Burn" is only right when quota would go to waste: the current pace leaves some unused,
        // and the weekly budget can afford it.
        if let session = provider.session, let left = session.timeLeft(at: now),
           left <= sessionHorizon, session.remaining >= 10,
           provider.pace(.session, now: now)?.leftover ?? 100 >= 10,
           verdict(for: provider, now: now) != .save {
            return Recommendation(
                kind: .burnWindow(.session), providerID: provider.id,
                sentence: "Burn \(provider.name), \(Int(session.remaining))% resets soon",
                badge: TimeText.compact(left), deadline: session.resetsAt,
                score: 2000 + 100 * (1 - left / sessionHorizon) + session.remaining / 2)
        }
        if let window = provider.weekly, let left = window.timeLeft(at: now),
           left <= planHorizon(provider), window.remaining >= 10,
           provider.pace(.weekly, now: now)?.leftover ?? 100 >= 10 {
            let limit = provider.preset == nil ? " weekly" : ""
            return Recommendation(
                kind: .burnWindow(.weekly), providerID: provider.id,
                sentence: "Burn \(provider.name), \(Int(window.remaining))%\(limit) resets soon",
                badge: TimeText.compact(left), deadline: window.resetsAt,
                score: 1500 + 100 * (1 - left / planHorizon(provider)) + window.remaining / 2)
        }

        let room = weekly ?? provider.session?.effectiveRemaining(at: now) ?? 0
        let isSaving = verdict(for: provider, now: now) == .save || provider.paceWarning(now: now) != nil
        let surplus = weeklySurplus(provider, now: now) ?? 0
        let period = provider.preset?.period.lowercased() ?? "week"
        let timer = provider.preset == nil ? provider.session : provider.weekly
        return Recommendation(
            kind: .useHealthy, providerID: provider.id,
            sentence: isSaving ? "Go easy on \(provider.name)" : "Use \(provider.name), it has the most room",
            badge: "\(Int(room))% left\(weekly == nil ? "" : " this \(period)")",
            deadline: timer?.timeLeft(at: now) != nil ? timer?.resetsAt : nil,
            score: (isSaving ? 100 : 1000) + room / 2 + surplus)
    }

    /// When a used-up provider becomes usable again.
    public static func backAt(_ provider: Provider, now: Date) -> Date? {
        if let weekly = provider.weekly, weekly.effectiveRemaining(at: now) <= emptyThreshold {
            return weekly.timeLeft(at: now) == nil ? nil : weekly.resetsAt
        }
        return provider.session?.timeLeft(at: now) == nil ? nil : provider.session?.resetsAt
    }
}
