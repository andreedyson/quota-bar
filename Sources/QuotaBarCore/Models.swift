import Foundation

public enum WindowKind: String, Codable, CaseIterable, Sendable {
    case session, weekly

    public var duration: TimeInterval {
        switch self {
        case .session: 5 * 3600
        case .weekly: 7 * 86400
        }
    }
}

/// One rolling quota window. `remaining` is always percent LEFT (100 = untouched).
public struct QuotaWindow: Codable, Equatable, Sendable {
    public var remaining: Double
    public var resetsAt: Date?

    public init(remaining: Double = 100, resetsAt: Date? = nil) {
        self.remaining = min(100, max(0, remaining))
        self.resetsAt = resetsAt
    }

    /// The countdown reached zero and nobody has refreshed the window yet.
    public func hasReset(at now: Date) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= now
    }

    /// What is really available: a window past its reset is full again.
    public func effectiveRemaining(at now: Date) -> Double {
        hasReset(at: now) ? 100 : remaining
    }

    public func timeLeft(at now: Date) -> TimeInterval? {
        guard let resetsAt, resetsAt > now else { return nil }
        return resetsAt.timeIntervalSince(now)
    }
}

public struct ResetTicket: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var expiresAt: Date?

    public init(id: UUID = UUID(), expiresAt: Date? = nil) {
        self.id = id
        self.expiresAt = expiresAt
    }
}

public enum ProviderAccent: String, Codable, CaseIterable, Sendable {
    case terracotta, emerald, indigo, amber, rose, graphite
}

public struct Provider: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var accent: ProviderAccent
    public var isEnabled: Bool
    public var session: QuotaWindow?
    public var weekly: QuotaWindow?
    public var tickets: [ResetTicket]
    /// Nil means the numbers are entered by hand.
    public var source: UsageSource?
    /// Nil until the first edit, so untouched defaults are never shown as real usage.
    public var updatedAt: Date?
    public var preset: UsagePreset?
    public var alertLevels: [Int]?
    public var notifyOnRefill: Bool?
    public var history: [UsageDay]?
    public var codingSession: CodingSession?
    public var monthlyUSD: Double?

    public init(
        id: UUID = UUID(), name: String, accent: ProviderAccent, isEnabled: Bool = true,
        session: QuotaWindow? = nil, weekly: QuotaWindow? = nil,
        tickets: [ResetTicket] = [], source: UsageSource? = nil, updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.accent = accent
        self.isEnabled = isEnabled
        self.session = session
        self.weekly = weekly
        self.tickets = tickets
        self.source = source
        self.updatedAt = updatedAt
    }

    public subscript(kind: WindowKind) -> QuotaWindow? {
        get { kind == .session ? session : weekly }
        set { if kind == .session { session = newValue } else { weekly = newValue } }
    }

    /// The ticket to spend first. Tickets without a known expiry come last.
    public var nextTicket: ResetTicket? {
        tickets.min { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var showsTimerInMenuBar = true
    public var notificationsEnabled = false
    public var autoDisablesSoftAwake = false
    public var blursAccountEmail = true
    public var showsPercentInMenuBar = true
    public var placement = AppPlacement.notch
    public var diskWarningGB = 10
    public var compact = false
    public var presenting = false
    public var autoUpdates = false
    public var quotaWidget = false
    public var healthWidget = false
    public var notchMetric = DisplayMetric.quota
    public var notchDetail = DisplayMetric.timer
    public var menuMetric = DisplayMetric.quota
    public var shortcut = OpenShortcut.controlOptionQ

    public init() {}

    /// Missing keys fall back to defaults, so state files from older versions still load.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys, _ fallback: Bool) throws -> Bool {
            try values.decodeIfPresent(Bool.self, forKey: key) ?? fallback
        }
        showsTimerInMenuBar = try flag(.showsTimerInMenuBar, showsTimerInMenuBar)
        notificationsEnabled = try flag(.notificationsEnabled, notificationsEnabled)
        autoDisablesSoftAwake = try flag(.autoDisablesSoftAwake, autoDisablesSoftAwake)
        blursAccountEmail = try flag(.blursAccountEmail, blursAccountEmail)
        showsPercentInMenuBar = try flag(.showsPercentInMenuBar, showsPercentInMenuBar)
        diskWarningGB = (try? values.decode(Int.self, forKey: .diskWarningGB)) ?? 10
        if ![0, 5, 10, 20, 50, 100].contains(diskWarningGB) { diskWarningGB = 10 }
        compact = try flag(.compact, compact)
        presenting = try flag(.presenting, presenting)
        autoUpdates = try flag(.autoUpdates, autoUpdates)
        quotaWidget = try flag(.quotaWidget, quotaWidget)
        healthWidget = try flag(.healthWidget, healthWidget)
        notchMetric = (try? values.decode(DisplayMetric.self, forKey: .notchMetric)) ?? .quota
        notchDetail = (try? values.decode(DisplayMetric.self, forKey: .notchDetail)) ?? (showsTimerInMenuBar ? .timer : .none)
        menuMetric = (try? values.decode(DisplayMetric.self, forKey: .menuMetric)) ?? (showsPercentInMenuBar ? .quota : .none)
        // A choice from a newer version must not make the whole file unreadable.
        placement = (try? values.decode(AppPlacement.self, forKey: .placement)) ?? placement
        shortcut = (try? values.decode(OpenShortcut.self, forKey: .shortcut)) ?? shortcut
    }
}

public struct AppState: Codable, Equatable, Sendable {
    public var providers: [Provider]
    public var settings: AppSettings
    /// The provider the user chose to follow instead of the automatic pick.
    public var pinnedID: UUID?

    public init(providers: [Provider], settings: AppSettings = AppSettings(), pinnedID: UUID? = nil) {
        self.providers = providers
        self.settings = settings
        self.pinnedID = pinnedID
    }

    /// Visible providers in list order, with the pinned one first.
    public var visibleProviders: [Provider] {
        let enabled = providers.filter(\.isEnabled)
        return enabled.filter { $0.id == pinnedID } + enabled.filter { $0.id != pinnedID }
    }

    public static var defaults: AppState {
        AppState(providers: [
            Provider(name: "Claude", accent: .terracotta, session: QuotaWindow(), weekly: QuotaWindow(),
                     source: .claude(configDirectory: nil)),
            Provider(name: "Codex", accent: .emerald, session: QuotaWindow(), weekly: QuotaWindow(), source: .codex),
            Provider(name: "Antigravity", accent: .indigo, session: QuotaWindow(), weekly: QuotaWindow(),
                     source: .antigravity),
        ])
    }
}
