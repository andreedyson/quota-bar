import Foundation

/// How fast a window is being used, from its start until the last reading.
public struct Pace: Equatable, Sendable {
    public var kind: WindowKind
    /// Percent per hour for the 5-hour window, percent per day for the weekly one.
    public var rate: Double
    /// The highest rate that still lasts until the reset.
    public var sustainableRate: Double
    public var emptyAt: Date
    public var resetsAt: Date

    /// One busy day says little about a week, so early weekly averages do not raise a warning.
    var isSettled: Bool

    /// Share of the window that would be spent without quota.
    var shortfall: Double { max(0, resetsAt.timeIntervalSince(emptyAt) / kind.duration) }

    /// Runs out clearly before the reset. Small misses are not worth a warning.
    public var isTooFast: Bool { isSettled && shortfall > 0.1 }

    /// Percent that will still be unused at the reset.
    public var leftover: Double {
        max(0, rate * emptyAt.timeIntervalSince(resetsAt) / Self.unit(kind))
    }

    static func unit(_ kind: WindowKind) -> TimeInterval { kind == .session ? 3600 : 86400 }

    /// Nil while there is too little to go on, or nothing left to pace.
    public init?(_ window: QuotaWindow, kind: WindowKind, readAt: Date, now: Date) {
        guard let resetsAt = window.resetsAt, resetsAt > now, window.remaining > BurnEngine.emptyThreshold else { return nil }
        let elapsed = readAt.timeIntervalSince(resetsAt - kind.duration)
        let used = 100 - window.remaining
        let (minElapsed, minUsed): (TimeInterval, Double) = kind == .session ? (15 * 60, 5) : (12 * 3600, 10)
        guard elapsed >= minElapsed, used >= minUsed else { return nil }
        let perSecond = used / elapsed
        self.kind = kind
        self.resetsAt = resetsAt
        isSettled = kind == .session || elapsed >= 2 * 86400 || used >= 50
        rate = perSecond * Self.unit(kind)
        sustainableRate = window.remaining / resetsAt.timeIntervalSince(readAt) * Self.unit(kind)
        emptyAt = readAt + window.remaining / perSecond
    }

    private var unitName: String { kind == .session ? "an hour" : "a day" }
    private func percent(_ value: Double) -> String { "\(Int(max(1, value.rounded(.down))))%" }

    /// `Slow down: 5h runs out in 1h 20m. Aim for 9% an hour.`
    public func warning(now: Date) -> String {
        let name = kind == .session ? "5h" : "week"
        let left = TimeText.compact(emptyAt.timeIntervalSince(now))
        return "Slow down: \(name) runs out in \(left). Aim for \(percent(sustainableRate)) \(unitName)."
    }

    /// `5h: using 12% an hour, lasts until the reset`
    public func summary(now: Date) -> String {
        let name = kind == .session ? "5h" : "Week"
        let outlook = emptyAt >= resetsAt
            ? "lasts until the reset" : "runs out in \(TimeText.compact(emptyAt.timeIntervalSince(now)))"
        return "\(name): using \(percent(rate)) \(unitName), \(outlook)"
    }
}

extension QuotaWindow {
    /// Percent that would be left right now if the quota were spread evenly until the reset.
    public func evenPace(_ kind: WindowKind, at now: Date) -> Double? {
        timeLeft(at: now).map { min(1, $0 / kind.duration) * 100 }
    }
}

extension Provider {
    public func pace(_ kind: WindowKind, now: Date) -> Pace? {
        guard preset == nil, let window = self[kind], let updatedAt else { return nil }
        return Pace(window, kind: kind, readAt: min(updatedAt, now), now: now)
    }

    /// The one pace warning worth showing: whichever window falls short the most.
    public func paceWarning(now: Date) -> Pace? {
        if let weekly, weekly.effectiveRemaining(at: now) <= BurnEngine.emptyThreshold { return nil }
        // An expiring banked reset refills the 5-hour window, so there is no reason to hold back.
        let refillIsDue = tickets.contains {
            guard let expiry = $0.expiresAt, expiry > now else { return false }
            return expiry.timeIntervalSince(now) <= BurnEngine.ticketHorizon
        }
        return WindowKind.allCases
            .filter { !($0 == .session && refillIsDue) }
            .compactMap { pace($0, now: now) }.filter(\.isTooFast)
            .max { $0.shortfall < $1.shortfall }
    }
}
