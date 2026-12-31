import QuotaBarCore
import SwiftUI

struct NotchRootView: View {
    let store: AppStore
    let monitor: MacMonitor
    let sync: UsageSync
    let notifier: Notifier?
    let controller: NotchController
    var quit: () -> Void

    @ViewState private var isDenied = false
    @ViewState private var launchAtLogin = false
    @ViewState private var loginNeedsApproval = false
    @ViewState private var loginError: String?

    private var topEarRadius: CGFloat { controller.isExpanded ? 16 : 6 }
    private var bottomRadius: CGFloat { controller.isExpanded ? 24 : 10 }

    /// Symmetrical wing width around the physical camera notch when collapsed.
    /// Kept tight so app menus (left) and menu bar icons (right) remain accessible.
    private var closedWingWidth: CGFloat {
        if store.settings.presenting { return 38 }
        let left = store.settings.notchMetric
        let right = store.settings.notchDetail
        if left == .quota && (right == .none || (right == .timer && store.menuBarDeadline == nil)) { return 46 }
        if left == .quota && right == .timer { return 56 }
        return 66
    }

    private var closedTotalWidth: CGFloat {
        controller.geometry.hardwareNotchWidth + closedWingWidth * 2 + topEarRadius * 2
    }

    private var expandedTotalWidth: CGFloat {
        controller.geometry.expandedWidth
    }

    private var recommendedProvider: Provider? {
        guard let id = store.recommendation.providerID else { return nil }
        return store.providers.first { $0.id == id }
    }

    private var activeAccent: Color {
        if monitor.risk != nil { return .danger }
        if store.settings.presenting { return .white }
        if store.recommendation.kind == .wait || store.recommendation.kind == .setUp {
            return monitor.isSoftAwake ? .awake : .white.opacity(0.6)
        }
        return recommendedProvider?.accent.color ?? .white.opacity(0.75)
    }

    var body: some View {
        let shape = NotchShape(topCornerRadius: topEarRadius, bottomCornerRadius: bottomRadius)

        VStack(spacing: 0) {
            if controller.isExpanded {
                expandedContent
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                closedContent
                    .transition(.opacity)
            }
        }
        .frame(width: controller.isExpanded ? expandedTotalWidth : closedTotalWidth)
        .background {
            if controller.isExpanded {
                LinearGradient(
                    colors: [
                        Color.black,
                        Color.black,
                        Color(red: 0.055, green: 0.06, blue: 0.075),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .clipShape(shape)
            } else {
                shape.fill(Color.black)
            }
        }
        .overlay {
            shape.stroke(notchBorderColor, lineWidth: controller.isExpanded ? 0.85 : (monitor.risk != nil ? 1.0 : 0.6))
        }
        .clipShape(shape)
        .shadow(
            color: .black.opacity(controller.isExpanded ? 0.58 : (controller.isHoveringClosed ? 0.35 : 0)),
            radius: controller.isExpanded ? 22 : 8,
            x: 0,
            y: controller.isExpanded ? 12 : 4
        )
        .contentShape(shape)
        .onHover { hovering in
            controller.handleHoverChanged(hovering)
        }
        .onTapGesture {
            if !controller.isExpanded {
                controller.open(activate: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .onAppear {
            syncLoginStatus()
            controller.updateClosedWidth(closedTotalWidth)
        }
        .onChange(of: closedTotalWidth) { _, newWidth in
            controller.updateClosedWidth(newWidth)
        }
    }

    private var notchBorderColor: Color {
        if monitor.risk != nil { return Color.danger.opacity(controller.isExpanded ? 0.55 : 0.7) }
        if controller.isExpanded { return Color.white.opacity(0.11) }
        if controller.isHoveringClosed { return activeAccent.opacity(0.45) }
        return Color.white.opacity(0.05)
    }

    // MARK: - Closed Notch (Flanking the Physical Camera)

    private var closedContent: some View {
        let settings = store.settings
        return HStack(spacing: 0) {
            HStack(spacing: 4) {
                if settings.presenting {
                    Image(systemName: "eye.slash")
                } else {
                    metricView(settings.notchMetric)
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 4)
            .frame(width: closedWingWidth, alignment: .trailing)

            Color.clear.frame(width: controller.geometry.hardwareNotchWidth)

            HStack(spacing: 4) {
                if !settings.presenting && settings.notchDetail != .none &&
                   (settings.notchDetail != .timer || store.menuBarDeadline != nil) {
                    metricView(settings.notchDetail)
                } else if !monitor.isAwake && monitor.risk == nil {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(controller.isHoveringClosed ? 0.75 : 0.35))
                }
                if monitor.risk != nil {
                    Circle()
                        .fill(Color.danger)
                        .frame(width: 6, height: 6)
                } else if monitor.isAwake {
                    let dotColor: Color = monitor.isSleepDisabled ? .warning : .awake
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 5)
            .frame(width: closedWingWidth, alignment: .leading)
        }
        .padding(.horizontal, topEarRadius)
        .frame(height: max(32, controller.geometry.hardwareNotchHeight))
    }

    @ViewBuilder private func metricView(_ metric: DisplayMetric) -> some View {
        if metric != .none {
            HStack(spacing: 4) {
                if metric == .quota, let remaining = store.pickRemaining, let provider = recommendedProvider {
                    MicroRing(progress: remaining / 100, color: provider.accent.color, size: 12, lineWidth: 2)
                } else if metric != .timer {
                    Image(systemName: metric.symbol).foregroundStyle(.secondary)
                }
                Text(metric.value(store, monitor, short: true)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.78)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.rawValue) \(metric.value(store, monitor))")
        }
    }

    // MARK: - Expanded Notch

    private var expandedContent: some View {
        VStack(spacing: 0) {
            topWingBar
            VStack(alignment: .leading, spacing: 11) {
                if store.settings.presenting {
                    if let risk = monitor.risk { RiskBanner(risk: risk) }
                    HStack {
                        Label("Presentation Mode", systemImage: "eye.slash").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        if monitor.isSleepDisabled { Pill(text: "Won't sleep", color: .warning) }
                        Button("Show QuotaBar") { setPresentation(false) }.buttonStyle(ChipButtonStyle())
                    }
                } else {
                    notices
                    if controller.activeTab == .quotas {
                        quotasBody
                    } else {
                        ScrollView {
                            GuardPanel(store: store, monitor: monitor)
                                .padding(.vertical, 1)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxHeight: controller.geometry.expandedCanvasHeight - 100)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, topEarRadius + 16)
            .padding(.top, 10)
            .padding(.bottom, 15)
        }
    }

    /// Top bar integrated into the left & right wings flanking the MacBook Air camera notch.
    private var topWingBar: some View {
        let wingHeight = max(36, controller.geometry.hardwareNotchHeight + 2)
        return HStack(spacing: 0) {
            // Left wing: clean borderless tab switcher
            HStack(spacing: 4) {
                ForEach(NotchTab.allCases, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center: physical camera cutout clearance
            Color.clear
                .frame(width: controller.geometry.hardwareNotchWidth)

            // Right wing: clean borderless utility glyphs
            HStack(spacing: 4) {
                Menu {
                    Button("Custom or Connected Provider") { addProvider(nil) }
                    Divider()
                    Section("Import Usage Manually") {
                        ForEach(UsagePreset.allCases, id: \.self) { preset in
                            Button(preset.rawValue) { addProvider(preset) }
                        }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 12)).frame(width: 24, height: 24)
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                .help("Add Provider")
                .accessibilityLabel("Add Provider")
                .disabled(store.settings.presenting)

                Button { toggleNotifications() } label: {
                    Image(systemName: store.settings.notificationsEnabled ? "bell.fill" : "bell.slash")
                }
                .buttonStyle(NotchIconButtonStyle(tint: store.settings.notificationsEnabled ? .white : nil))
                .help(store.settings.notificationsEnabled
                    ? "Notifications are on for quota, resets, heat and battery"
                    : "Notifications are off, including heat and low battery alerts")
                .accessibilityLabel("Notifications")

                Menu {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { toggleLaunchAtLogin($0) }
                    ))
                    Toggle("Presentation Mode", isOn: Binding(get: { store.settings.presenting }, set: setPresentation))
                    Toggle("Compact Mode", isOn: setting(\.compact))
                    Menu("Desktop Widgets") {
                        Toggle("Quota Left", isOn: setting(\.quotaWidget))
                        Toggle("Mac Health", isOn: setting(\.healthWidget))
                    }
                    Menu("Collapsed Notch") {
                        metricPicker("Left Side", \.notchMetric)
                        metricPicker("Right Side", \.notchDetail)
                    }
                    Toggle("Blur Account Email", isOn: Binding(
                        get: { store.settings.blursAccountEmail },
                        set: { store.settings.blursAccountEmail = $0 }
                    ))
                    Divider()
                    Picker("Show QuotaBar In", selection: Binding(
                        get: { store.settings.placement },
                        set: { store.settings.placement = $0 }
                    )) {
                        ForEach(AppPlacement.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if store.settings.placement.showsMenuBarIcon {
                        metricPicker("Menu Bar Indicator", \.menuMetric)
                    }
                    UpdateMenu(store: store)
                    Picker("Keyboard Shortcut", selection: Binding(
                        get: { store.settings.shortcut },
                        set: { store.settings.shortcut = $0 }
                    )) {
                        ForEach(OpenShortcut.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.58))
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Settings: login, notch or menu bar, keyboard shortcut and email privacy")
                .accessibilityLabel("Settings")

                Button(action: quit) {
                    Image(systemName: "power")
                }
                .buttonStyle(NotchIconButtonStyle())
                .keyboardShortcut("q")
                .help("Quit QuotaBar (⌘Q)")
                .accessibilityLabel("Quit QuotaBar")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, topEarRadius + 16)
        .frame(height: wingHeight)
    }

    private func setPresentation(_ enabled: Bool) {
        store.expandedID = nil
        store.settings.presenting = enabled
        store.flush()
    }

    private func setting<T>(_ key: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { store.settings[keyPath: key] }, set: { store.settings[keyPath: key] = $0 })
    }

    private func metricPicker(_ title: String, _ key: WritableKeyPath<AppSettings, DisplayMetric>) -> some View {
        Picker(title, selection: setting(key)) {
            ForEach(DisplayMetric.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu)
    }

    private func tabButton(_ tab: NotchTab) -> some View {
        let isSelected = controller.activeTab == tab
        let lowDisk = (monitor.disk?.free ?? .max) < Int64(store.settings.diskWarningGB) * 1_000_000_000
        let guardDotColor: Color? = tab == .macGuard
            ? (monitor.risk != nil ? .danger : (monitor.isSleepDisabled || lowDisk) ? .warning : monitor.isSoftAwake ? .awake : nil)
            : nil

        return Button {
            withAnimation(.drawer) {
                controller.activeTab = tab
                if tab == .macGuard { store.expandedID = nil }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab == .quotas ? "gauge.with.dots.needle.67percent" : "shield.lefthalf.filled")
                    .font(.system(size: 10, weight: .semibold))
                Text(tab.rawValue)
                    .font(.system(size: 11.5, weight: .semibold))
                if let guardDotColor {
                    Circle()
                        .fill(guardDotColor)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .foregroundStyle(isSelected ? .white : .white.opacity(0.48))
            .padding(.horizontal, 9)
            .frame(height: 23)
            .background(isSelected ? Color.white.opacity(0.12) : Color.clear, in: Capsule())
            .fixedSize()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quotas Tab Content

    @ViewBuilder
    private var quotasBody: some View {
        if let expandedID = store.expandedID,
           let provider = store.providers.first(where: { $0.id == expandedID }) {
            focusedEditor(for: provider)
        } else {
            let automatic = store.state.visibleProviders.filter { $0.source != nil }
            let needsSetup = !automatic.isEmpty && store.state.visibleProviders.allSatisfy { $0.updatedAt == nil }
            if needsSetup {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sync.isBusy ? "Checking signed-in tools…" : "No usage connected yet")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Sign in to a tool below or use + to enter usage manually.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if sync.isBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Button("Check again") { sync.retryMissing(store: store) }.buttonStyle(ChipButtonStyle())
                    }
                }
                .padding(.vertical, 5)
                Hairline()
            } else if !store.settings.compact {
                NotchBurnBanner(store: store, sync: sync)
                Hairline()
            } else if let risk = monitor.risk {
                RiskBanner(risk: risk)
            }

            let enabled = store.state.visibleProviders
            let hidden = store.providers.filter { !$0.isEnabled }

            if enabled.isEmpty {
                VStack(spacing: 8) {
                    Text("No active providers.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button {
                        withAnimation(.drawer) { store.addProvider() }
                    } label: {
                        Label("Add Provider", systemImage: "plus").labelStyle(TightLabel())
                    }
                    .buttonStyle(ChipButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                let list = ProviderList(store: store, sync: sync, controller: controller)
                    .padding(.horizontal, -10)

                if enabled.count > 4 {
                    ScrollView { list }
                        .scrollIndicators(.never)
                        .frame(maxHeight: 380)
                } else {
                    list
                }
            }

            if !hidden.isEmpty {
                HStack(spacing: 6) {
                    Text("Hidden")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                    ForEach(hidden) { provider in
                        HiddenProviderChip(store: store, provider: provider)
                    }
                    Spacer(minLength: 0)
                }
            }

            if !store.settings.compact {
                CompactGuardDock(store: store, monitor: monitor) {
                    withAnimation(.drawer) { controller.activeTab = .macGuard }
                }
            } else if monitor.isSleepDisabled {
                Pill(text: "Lid-Closed On", symbol: "exclamationmark.triangle.fill", color: .warning)
            }
        }
    }

    private func focusedEditor(for provider: Provider) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.drawer) { store.expandedID = nil }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                        Text("Back")
                    }
                }
                .buttonStyle(ChipButtonStyle())

                ProviderLogo(provider: provider)
                Text(provider.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Picker("Provider view", selection: Binding(
                    get: { store.showsInsights }, set: { store.showsInsights = $0 }
                )) {
                    Text("Usage").tag(false)
                    Text("Insights & Alerts").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).controlSize(.small).fixedSize()
                DeleteProviderButton(store: store, provider: provider)
                    .id(provider.id)
            }

            Hairline()

            ScrollView {
                Group {
                    if store.showsInsights {
                        ProviderInsights(store: store, provider: provider)
                    } else {
                        ProviderEditor(store: store, sync: sync, provider: provider)
                    }
                }
                .id(provider.id)
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: min(440, controller.geometry.expandedCanvasHeight - 148))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Inline System Notices

    @ViewBuilder
    private var notices: some View {
        if let release = Updates.shared.release, Updates.shared.status == nil {
            HStack {
                Text("QuotaBar \(release.version) is available").font(.system(size: 11))
                Spacer()
                Button("Later") { Updates.shared.dismiss() }.buttonStyle(ChipButtonStyle())
                Button("Install") { Updates.shared.install(release) }
                    .buttonStyle(ChipButtonStyle()).disabled(Updates.shared.busy)
            }
        }
        if let status = Updates.shared.status {
            HStack {
                Text(status).font(.system(size: 11))
                Spacer()
                if !Updates.shared.busy {
                    Button("OK") { Updates.shared.dismiss() }.buttonStyle(ChipButtonStyle())
                }
            }
        }
        if isDenied {
            noticeText("Allow QuotaBar in System Settings › Notifications first.", color: .warning)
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
            noticeText("Launch at Login failed: \(loginError)", color: .warning)
        }
        if controller.isShortcutTaken {
            noticeText("\(store.settings.shortcut.label) is used by another app. Pick another Keyboard Shortcut in the gear menu.", color: .warning)
        }
        if let error = store.saveError {
            noticeText("Changes are not being saved: \(error)", color: .danger)
        }
    }

    private func noticeText(_ message: String, color: Color) -> some View {
        Text(message)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Helpers

    private func syncLoginStatus() {
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
    }

    private func toggleLaunchAtLogin(_ enable: Bool) {
        loginError = LoginItem.setEnabled(enable)
        syncLoginStatus()
    }

    private func addProvider(_ preset: UsagePreset?) {
        withAnimation(.drawer) {
            controller.activeTab = .quotas
            store.addProvider(preset)
        }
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

/// Borderless hero recommendation strip sitting directly on the obsidian notch surface.
private struct NotchBurnBanner: View {
    let store: AppStore
    let sync: UsageSync

    var body: some View {
        let pick = store.recommendation
        let provider = store.providers.first { $0.id == pick.providerID }
        let color = pick.kind == .wait || pick.kind == .setUp ? Color.white.opacity(0.6) : provider?.accent.color ?? .white.opacity(0.6)

        HStack(spacing: 9) {
            Image(systemName: pick.isPinned ? "pin.fill" : symbol(pick.kind))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(isChecking ? "Checking your usage…" : pick.sentence)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let saving {
                    Text(saving)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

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
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var isChecking: Bool { store.recommendation.kind == .setUp && sync.isBusy }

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
