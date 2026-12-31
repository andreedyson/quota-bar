import Foundation
import Observation
import QuotaBarCore

@MainActor @Observable
final class AppStore {
    private(set) var now = Date()
    private(set) var state: AppState
    private(set) var saveError: String?
    var expandedID: UUID? {
        didSet { if expandedID != oldValue { showsInsights = false } }
    }
    var showsInsights = false

    @ObservationIgnored var onChange: (AppState) -> Void = { _ in }
    @ObservationIgnored private var baseline: AppState?
    @ObservationIgnored private let file: StateFile?
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    var isFirstLaunch: Bool {
        guard let file else { return false }
        return !FileManager.default.fileExists(atPath: file.url.path)
    }

    init(file: StateFile?) {
        self.file = file
        state = file?.load() ?? .defaults
    }

    init(preview: AppState) {
        file = nil
        state = preview
    }

    var providers: [Provider] { state.providers }
    var settings: AppSettings {
        get { state.settings }
        set { mutate { $0.settings = newValue } }
    }
    var recommendation: Recommendation { BurnEngine.recommend(state.providers, pinnedID: state.pinnedID, now: now) }

    /// Percent left for the current pick, shown in the closed notch and the menu bar.
    var pickRemaining: Double? {
        guard let id = recommendation.providerID, let provider = providers.first(where: { $0.id == id }),
              provider.updatedAt != nil else { return nil }
        let weekly = provider.weekly?.effectiveRemaining(at: now)
        let session = provider.session?.effectiveRemaining(at: now)
        // With the week used up, a full 5-hour window is not usable quota.
        if let weekly, BurnEngine.verdict(for: provider, now: now) == .out { return min(weekly, session ?? 100) }
        return session ?? weekly
    }

    /// The next 5-hour reset among visible providers, for "Until 5h Reset".
    var nextSessionReset: Date? {
        providers.filter(\.isEnabled).compactMap(\.session?.resetsAt).filter { $0 > now }.min()
    }

    /// Never pair one provider's percentage with another provider's reset.
    var menuBarDeadline: Date? {
        recommendation.deadline.flatMap { $0 > now ? $0 : nil }
    }

    func tick() {
        now = Date()
        if state.providers.contains(where: { $0.tickets.contains { ($0.expiresAt ?? .distantFuture) <= now } }) {
            mutate { state in
                for index in state.providers.indices { state.providers[index].pruneExpiredTickets(now: now) }
            }
        }
    }

    func update(_ id: UUID, _ body: (inout Provider, Date) -> Void) {
        now = Date()
        mutate { state in
            guard let index = state.providers.firstIndex(where: { $0.id == id }) else { return }
            body(&state.providers[index], now)
        }
    }

    func apply(_ usage: LiveUsage, to id: UUID) {
        update(id) { $0.apply(usage, now: $1) }
    }

    func addProvider(_ preset: UsagePreset? = nil) {
        let used = Set(providers.map(\.accent))
        let accent = ProviderAccent.allCases.first { !used.contains($0) } ?? .graphite
        var provider = Provider(name: preset?.rawValue ?? "New Provider", accent: accent,
                                session: preset == nil ? QuotaWindow() : nil, weekly: QuotaWindow())
        provider.preset = preset
        mutate { $0.providers.append(provider) }
        expandedID = provider.id
    }

    func remove(_ id: UUID) {
        if expandedID == id { expandedID = nil }
        mutate {
            $0.providers.removeAll { $0.id == id }
            if $0.pinnedID == id { $0.pinnedID = nil }
        }
    }

    func move(_ id: UUID, to target: UUID) {
        mutate { $0.moveProvider(id, to: target) }
    }

    /// Only one provider is pinned at a time; pinning another replaces it.
    func togglePin(_ id: UUID) {
        mutate { $0.pinnedID = $0.pinnedID == id ? nil : id }
    }

    private func mutate(_ body: (inout AppState) -> Void) {
        var copy = state
        body(&copy)
        guard copy != state else { return }
        if baseline == nil { baseline = state }
        state = copy
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            // Slider drags produce many changes; write once they settle.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        let previous = baseline ?? state
        baseline = nil
        var next = state
        for index in next.providers.indices {
            let provider = next.providers[index]
            if let old = previous.providers.first(where: { $0.id == provider.id }) {
                next.providers[index].record(since: old, now: now)
            }
        }
        if next != state { state = next }
        do {
            try file?.save(state)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
        onChange(previous)
    }
}
