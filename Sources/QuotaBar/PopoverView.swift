import QuotaBarCore
import SwiftUI

struct PopoverView: View {
    let store: AppStore
    let monitor: MacMonitor
    let sync: UsageSync
    let notifier: Notifier?
    var maxListHeight: CGFloat
    var quit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BurnBanner(store: store, sync: sync)
            Hairline()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.providers) { provider in
                        if provider.id != store.providers.first?.id {
                            Hairline().padding(.horizontal, Layout.gutter)
                        }
                        ProviderRow(store: store, sync: sync, provider: provider)
                    }
                    if store.providers.isEmpty {
                        Text("No providers yet. Add one below.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 28)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .frame(maxHeight: maxListHeight)
            Hairline()
            GuardPanel(store: store, monitor: monitor)
            Hairline()
            FooterBar(store: store, notifier: notifier, quit: quit)
        }
        .frame(width: Layout.width)
    }
}

private struct BurnBanner: View {
    let store: AppStore
    let sync: UsageSync

    var body: some View {
        let pick = store.recommendation
        let provider = store.providers.first { $0.id == pick.providerID }
        let color = pick.kind == .wait || pick.kind == .setUp ? Color.secondary : provider?.accent.color ?? .secondary
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: symbol(pick.kind))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 16)
                Text(isChecking ? "Checking your usage…" : pick.sentence)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if isChecking {
                    ProgressView().controlSize(.mini)
                } else if pick.kind == .setUp {
                    Button(pick.badge) {
                        withAnimation(.drawer) { store.expandedID = store.providers.first(where: \.isEnabled)?.id }
                    }
                    .buttonStyle(ChipButtonStyle())
                } else {
                    Pill(text: pick.badge, color: color)
                }
            }
            if let saving {
                Text(saving)
                    .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1)
                    .padding(.leading, 24)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }

    private var isChecking: Bool { store.recommendation.kind == .setUp && sync.isBusy }

    /// The other half of the advice: what to leave alone for now.
    private var saving: String? {
        let pickID = store.recommendation.providerID
        let names = store.providers
            .filter { $0.isEnabled && $0.id != pickID && BurnEngine.verdict(for: $0, now: store.now) == .save
                && $0.paceWarning(now: store.now) == nil }
            .map(\.name)
        return names.isEmpty ? nil : "Save \(names.formatted(.list(type: .and)))"
    }

    private func symbol(_ kind: Recommendation.Kind) -> String {
        switch kind {
        case .useTicket: "ticket.fill"
        case .burnWindow: "flame.fill"
        case .useHealthy: "arrow.right.circle.fill"
        case .wait: "cup.and.saucer.fill"
        case .setUp: "square.and.pencil"
        }
    }
}

private struct FooterBar: View {
    let store: AppStore
    let notifier: Notifier?
    var quit: () -> Void
    @ViewState private var isDenied = false
    @ViewState private var launchAtLogin = false
    @ViewState private var loginNeedsApproval = false
    @ViewState private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isDenied {
                Text("Allow QuotaBar in System Settings › Notifications first.")
                    .font(.system(size: 11)).foregroundStyle(Color.warning)
            }
            if loginNeedsApproval {
                HStack(spacing: 6) {
                    Text("Allow QuotaBar in Login Items to start at login.")
                        .font(.system(size: 11)).foregroundStyle(Color.warning)
                    Spacer(minLength: 4)
                    Button("Open") { LoginItem.openSystemSettings() }
                        .buttonStyle(ChipButtonStyle())
                }
            }
            if let loginError {
                Text("Launch at Login failed: \(loginError)")
                    .font(.system(size: 11)).foregroundStyle(Color.warning)
            }
            if let error = store.saveError {
                Text("Changes are not being saved: \(error)")
                    .font(.system(size: 11)).foregroundStyle(Color.danger)
            }
            HStack(spacing: 6) {
                Button { withAnimation(.drawer) { store.addProvider() } } label: {
                    Label("Add Provider", systemImage: "plus")
                }
                Spacer()
                Menu {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { toggleLaunchAtLogin($0) }
                    ))
                    Toggle("Show Timer in Menu Bar", isOn: Binding(
                        get: { store.settings.showsTimerInMenuBar },
                        set: { store.settings.showsTimerInMenuBar = $0 }
                    ))
                } label: {
                    Image(systemName: "gearshape").frame(width: 14)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Settings: Launch at Login and menu bar display")
                .accessibilityLabel("Settings")
                Button { toggleNotifications() } label: {
                    Image(systemName: store.settings.notificationsEnabled ? "bell.fill" : "bell.slash")
                        .frame(width: 14)
                }
                .help(store.settings.notificationsEnabled
                    ? "Notifications are on: 5h resets, expiring banked resets, heat and low battery while awake"
                    : "Notifications are off, including heat and low battery alerts")
                .accessibilityLabel("Notifications")
                .accessibilityValue(store.settings.notificationsEnabled ? "On" : "Off")
                Button("Quit", action: quit).keyboardShortcut("q")
            }
            .buttonStyle(ChipButtonStyle())
        }
        .labelStyle(TightLabel())
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, 10)
        .onAppear(perform: syncLoginStatus)
    }

    private func syncLoginStatus() {
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
    }

    private func toggleLaunchAtLogin(_ enable: Bool) {
        loginError = LoginItem.setEnabled(enable)
        syncLoginStatus()
    }

    private func toggleNotifications() {
        isDenied = false
        guard !store.settings.notificationsEnabled else { return store.settings.notificationsEnabled = false }
        Task {
            if await notifier?.requestPermission() == true {
                store.settings.notificationsEnabled = true
            } else {
                isDenied = true
            }
        }
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}

extension Animation {
    static var drawer: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(response: 0.32, dampingFraction: 0.88)
    }
}
