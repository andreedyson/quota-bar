import Foundation

/// Percentage points consumed. Session and plan windows overlap and must never be summed.
public struct Consumption: Codable, Equatable, Sendable {
    public var session = 0.0
    public var plan = 0.0
    public init() {}
    public var active: Bool { session > 0 || plan > 0 }

    public mutating func add(_ other: Self) {
        session += other.session
        plan += other.plan
    }

    public subscript(kind: WindowKind) -> Double { kind == .session ? session : plan }
}

public struct UsageDay: Codable, Equatable, Sendable {
    public let date: Date
    public var usage = Consumption()
    public init(date: Date) { self.date = date }
}

public struct CodingSession: Codable, Equatable, Sendable {
    public let start: Date
    public var end: Date?
    public var usage = Consumption()
    public init(start: Date) { self.start = start }
}

extension Provider {
    public var thresholds: [Int] { alertLevels ?? [20, 10] }

    /// Compare only readings of the same source. When a timer expired, count from the refill.
    public func consumption(since old: Provider, now: Date) -> Consumption {
        var result = Consumption()
        guard old.id == id, old.source == source, old.preset == preset, old.updatedAt != nil,
              updatedAt != nil, isEnabled, old.isEnabled else { return result }
        for kind in WindowKind.allCases {
            guard let before = old[kind], let after = self[kind], !after.hasReset(at: now) else { continue }
            let delta = max(0, before.effectiveRemaining(at: now) - after.remaining)
            if kind == .session { result.session = delta } else { result.plan = delta }
        }
        return result
    }

    /// Commit after slider edits settle, so dragging back and forth counts just the final change.
    public mutating func record(since old: Provider, now: Date, calendar: Calendar = .current) {
        guard old.session != session || old.weekly != weekly || old.updatedAt != updatedAt,
              updatedAt != nil, isEnabled else { return }
        let delta = consumption(since: old, now: now)
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -62, to: today) else { return }
        var days = (history ?? []).filter { $0.date >= cutoff }
        if let i = days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: today) }) {
            days[i].usage.add(delta)
        } else {
            var day = UsageDay(date: today)
            day.usage = delta
            days.append(day)
        }
        history = days
        if let codingSession, codingSession.end == nil, old.codingSession?.start == codingSession.start {
            self.codingSession?.usage.add(delta)
        }
    }

    public func buckets(weekly: Bool, now: Date, calendar: Calendar = .current) -> [UsageDay] {
        let unit: Calendar.Component = weekly ? .weekOfYear : .day
        guard let start = calendar.dateInterval(of: unit, for: now)?.start else { return [] }
        return (-6...0).compactMap { offset in
            guard let date = calendar.date(byAdding: unit, value: offset, to: start),
                  let interval = calendar.dateInterval(of: unit, for: date) else { return nil }
            var bucket = UsageDay(date: date)
            for day in history ?? [] where day.date >= interval.start && day.date < interval.end { bucket.usage.add(day.usage) }
            return bucket
        }
    }

    public func activeDays(now: Date, calendar: Calendar = .current) -> Int {
        (history ?? []).filter { $0.usage.active && calendar.isDate($0.date, equalTo: now, toGranularity: .month) }.count
    }

    public func crossedLevels(since old: Provider, now: Date) -> [WindowKind] {
        let delta = consumption(since: old, now: now)
        return WindowKind.allCases.filter { kind in
            guard delta[kind] > 0, let remaining = self[kind]?.remaining else { return false }
            return thresholds.contains { remaining <= Double($0) && remaining + delta[kind] > Double($0) }
        }
    }

    /// An empty window only becomes usable after every blocking window resets.
    public func availableAgain(now: Date) -> Date? {
        let empty = [session, weekly].compactMap { $0 }.filter { $0.effectiveRemaining(at: now) <= BurnEngine.emptyThreshold }
        guard !empty.contains(where: { $0.resetsAt == nil }) else { return nil }
        return empty.compactMap(\.resetsAt).max()
    }
}
