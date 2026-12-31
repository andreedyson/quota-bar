import Foundation

/// Where a provider's numbers come from. A provider without a source is edited by hand.
public enum UsageSource: Codable, Hashable, Sendable {
    /// `configDirectory` selects the login, like `CLAUDE_CONFIG_DIR`. Nil means `~/.claude`.
    case claude(configDirectory: String?)
    case codex
    case antigravity

    public var label: String {
        switch self {
        case .claude(let directory): directory.map { "Claude Code (\(($0 as NSString).lastPathComponent))" } ?? "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        }
    }

    /// Claude Code does not report banked resets, so those stay manual.
    public var reportsTickets: Bool { self == .codex }
}

/// One reading from a provider's own command line tool.
public struct LiveUsage: Equatable, Sendable {
    public var session: QuotaWindow?
    public var weekly: QuotaWindow?
    /// Expiry dates of banked resets. Nil when the tool does not report them.
    public var ticketExpiries: [Date?]?
    /// Email of the login these numbers belong to. Nil when the tool does not report it.
    public var account: String?

    public init(
        session: QuotaWindow? = nil, weekly: QuotaWindow? = nil, ticketExpiries: [Date?]? = nil, account: String? = nil
    ) {
        self.session = session
        self.weekly = weekly
        self.ticketExpiries = ticketExpiries
        self.account = account
    }
}

public enum LiveUsageError: Error, Equatable, Sendable {
    case notInstalled, noUsage, failed
}

public enum LiveUsageParser {
    /// Output of `claude -p "/usage" --output-format json`.
    public static func claude(_ data: Data, now: Date) throws -> LiveUsage {
        struct Reply: Decodable { var result: String? }
        guard let text = try? JSONDecoder().decode(Reply.self, from: data).result else { throw LiveUsageError.failed }
        var usage = LiveUsage()
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }) {
            if usage.session == nil, line.hasPrefix("current session:") {
                usage.session = claudeWindow(line, .session, now: now)
            } else if usage.weekly == nil, line.hasPrefix("current week (all models):") {
                usage.weekly = claudeWindow(line, .weekly, now: now)
            }
        }
        guard usage.session != nil || usage.weekly != nil else { throw LiveUsageError.noUsage }
        return usage
    }

    private static func claudeWindow(_ line: String, _ kind: WindowKind, now: Date) -> QuotaWindow? {
        // The plan name alone does not establish a session. Only accept a measured
        // allowance, never a percentage in a note after "unlimited" or "not active".
        guard let percent = line.firstMatch(of: #/^[^:]+:\s*(\d+(?:\.\d+)?)% used\b/#),
              let used = Double(percent.1), used <= 100 else { return nil }
        if kind == .session, let duration = line.firstMatch(of: #/\bof\s+(\d+(?:\.\d+)?)\s*([a-z]+)\b/#),
           Double(duration.1) != 5 || !["h", "hr", "hrs", "hour", "hours"].contains(String(duration.2)) {
            return nil
        }
        var reset: Date?
        if let match = line.firstMatch(of: #/resets (.+?)(?: \(([^)]+)\))?$/#) {
            var calendar = Calendar(identifier: .gregorian)
            if let zone = match.2 {
                guard let timeZone = timeZone(String(zone)) else { return QuotaWindow(remaining: 100 - used) }
                calendar.timeZone = timeZone
            }
            reset = ResetTimeParser.parse(String(match.1), now: now, calendar: calendar)
            // A moment that has just passed is read as next year's date.
            if let date = reset, date.timeIntervalSince(now) > kind.duration + 60 { reset = nil }
        }
        return QuotaWindow(remaining: 100 - used, resetsAt: reset)
    }

    private static func timeZone(_ lowercased: String) -> TimeZone? {
        TimeZone.knownTimeZoneIdentifiers.first { $0.lowercased() == lowercased }.flatMap(TimeZone.init(identifier:))
    }

    /// One JSON line answering `account/rateLimits/read` from `codex app-server`.
    public static func codex(_ data: Data) throws -> LiveUsage {
        struct Reply: Decodable { var result: Result? }
        struct Result: Decodable { var rateLimits: Limits?; var rateLimitsByLimitId: [String: Limits]?; var rateLimitResetCredits: Credits? }
        struct Limits: Decodable { var planType: String?; var primary: Window?; var secondary: Window? }
        struct Window: Decodable { var usedPercent: Double; var windowDurationMins: Int?; var resetsAt: Double? }
        struct Credits: Decodable { var availableCount: Int?; var credits: [Credit]? }
        struct Credit: Decodable { var status: String?; var expiresAt: Double? }

        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw LiveUsageError.failed }
        guard let result = reply.result else { throw LiveUsageError.noUsage }
        var usage = LiveUsage()
        guard let limits = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits else { throw LiveUsageError.noUsage }
        let plan = (limits.planType ?? result.rateLimits?.planType ?? "").lowercased()
        let weeklyOnly = ["prolite", "pro", "promax", "pro_100", "pro_200", "pro_500", "business_premium"].contains(plan)
        for window in [limits.primary, limits.secondary].compactMap({ $0 }) {
            let value = QuotaWindow(
                remaining: 100 - window.usedPercent, resetsAt: window.resetsAt.map(Date.init(timeIntervalSince1970:)))
            // Some plans only have a weekly window, so the position says nothing.
            switch window.windowDurationMins {
            case 300 where !weeklyOnly: usage.session = value
            case 10080: usage.weekly = value
            default: continue // Unknown or daily windows are neither 5-hour nor weekly.
            }
        }
        guard usage.session != nil || usage.weekly != nil else { throw LiveUsageError.noUsage }
        if let credits = result.rateLimitResetCredits {
            usage.ticketExpiries = credits.credits?
                .filter { ($0.status ?? "available") == "available" }
                .map { $0.expiresAt.map(Date.init(timeIntervalSince1970:)) }
                ?? Array(repeating: nil, count: credits.availableCount ?? 0)
        }
        return usage
    }

    /// The signed-in email from the log of an `agy` run. Its JSON output does not include it.
    public static func antigravityAccount(log: String) -> String? {
        log.matches(of: #/applyAuthResult: email=([^\s,]+@[^\s,]+)/#).last.map { String($0.1) }
    }

    /// Output of `agy usage --json`. Uses the Gemini group, which the Neon models draw from.
    public static func antigravity(_ data: Data) throws -> LiveUsage {
        struct Reply: Decodable { var command: Command? }
        struct Command: Decodable { var data: Payload? }
        struct Payload: Decodable { var groups: [Group]? }
        struct Group: Decodable { var name: String; var buckets: [Bucket] }
        struct Bucket: Decodable {
            var window: String
            var remaining_fraction: Double?
            var reset_time: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw LiveUsageError.failed }
        guard let group = reply.command?.data?.groups?.first(where: { $0.name.lowercased().contains("gemini") })
        else { throw LiveUsageError.noUsage }
        var usage = LiveUsage()
        for bucket in group.buckets {
            let window = QuotaWindow(
                // The field is left out when nothing remains.
                remaining: ((bucket.remaining_fraction ?? 0) * 100).rounded(),
                resetsAt: bucket.reset_time.flatMap { try? Date($0, strategy: .iso8601) })
            if bucket.window == "5h" { usage.session = window } else if bucket.window == "weekly" { usage.weekly = window }
        }
        guard usage.session != nil || usage.weekly != nil else { throw LiveUsageError.noUsage }
        return usage
    }
}

extension Provider {
    public mutating func apply(_ live: LiveUsage, now: Date) {
        session = live.session
        weekly = live.weekly
        if let expiries = live.ticketExpiries {
            // Keep the identity of known tickets so their reminders are not duplicated.
            var known = tickets
            tickets = expiries.map { expiry in
                if let index = known.firstIndex(where: { $0.expiresAt == expiry }) { return known.remove(at: index) }
                return ResetTicket(expiresAt: expiry)
            }
        }
        updatedAt = now
    }
}
