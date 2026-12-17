import Foundation

/// Every state change a provider can go through. `now` is always injected.
extension Provider {
    public mutating func setRemaining(_ value: Double, for kind: WindowKind, now: Date) {
        guard var window = self[kind] else { return }
        // Typing a percentage into an already reset window means a new window is in use.
        if window.hasReset(at: now) { refresh(kind, now: now); window = self[kind] ?? window }
        window.remaining = min(100, max(0, value.rounded()))
        self[kind] = window
        updatedAt = now
    }

    public mutating func nudge(_ delta: Double, for kind: WindowKind, now: Date) {
        guard let window = self[kind] else { return }
        setRemaining(window.effectiveRemaining(at: now) + delta, for: kind, now: now)
    }

    public mutating func setReset(_ date: Date?, for kind: WindowKind, now: Date) {
        guard self[kind] != nil else { return }
        if self[kind]!.hasReset(at: now) { self[kind]!.remaining = 100 }
        self[kind]!.resetsAt = date
        updatedAt = now
    }

    /// Accept a finished countdown. The 5-hour window waits for its next first prompt;
    /// the weekly one keeps its fixed weekly schedule.
    public mutating func refresh(_ kind: WindowKind, now: Date) {
        guard let window = self[kind] else { return }
        var next: Date?
        if kind == .weekly, var date = window.resetsAt {
            while date <= now { date += WindowKind.weekly.duration }
            next = date
        }
        self[kind] = QuotaWindow(remaining: 100, resetsAt: next)
        updatedAt = now
    }

    public mutating func startSession(now: Date) {
        guard let window = session else { return }
        session = QuotaWindow(
            remaining: window.effectiveRemaining(at: now),
            resetsAt: now + WindowKind.session.duration
        )
        updatedAt = now
    }

    /// Spend the ticket that expires first. Weekly-only providers get their weekly window back.
    @discardableResult
    public mutating func popTicket(now: Date) -> Bool {
        pruneExpiredTickets(now: now)
        guard let ticket = nextTicket else { return false }
        tickets.removeAll { $0.id == ticket.id }
        let kind: WindowKind = session != nil ? .session : .weekly
        self[kind] = QuotaWindow(remaining: 100, resetsAt: now + kind.duration)
        updatedAt = now
        return true
    }

    public mutating func resetWeekly(now: Date) {
        guard weekly != nil else { return }
        weekly = QuotaWindow(remaining: 100, resetsAt: now + WindowKind.weekly.duration)
        updatedAt = now
    }

    @discardableResult
    public mutating func pruneExpiredTickets(now: Date) -> Bool {
        let before = tickets.count
        tickets.removeAll { ($0.expiresAt ?? .distantFuture) <= now }
        return tickets.count != before
    }

    public mutating func apply(_ usage: ParsedUsage, now: Date) {
        for kind in WindowKind.allCases {
            guard let parsed = usage[kind] else { continue }
            if self[kind] == nil { self[kind] = QuotaWindow() }
            if let remaining = parsed.remaining { setRemaining(remaining, for: kind, now: now) }
            if let reset = parsed.resetsAt { setReset(reset, for: kind, now: now) }
        }
        if let count = usage.ticketCount {
            tickets = (0..<count).map { _ in ResetTicket(expiresAt: usage.ticketExpiresAt) }
        } else if let expiry = usage.ticketExpiresAt {
            if tickets.isEmpty { tickets = [ResetTicket(expiresAt: expiry)] } else { tickets[0].expiresAt = expiry }
        }
        updatedAt = now
    }
}
