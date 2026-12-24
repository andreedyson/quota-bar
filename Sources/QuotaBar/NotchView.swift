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
        store.settings.showsTimerInMenuBar && store.menuBarDeadline != nil ? 56 : 46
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
        let pick = store.recommendation
        let remaining = recommendedRemainingPercent

        return HStack(spacing: 0) {
            HStack(spacing: 4) {
                if let remaining, let provider = recommendedProvider {
                    MicroRing(progress: remaining / 100, color: provider.accent.color, size: 12, lineWidth: 2)
                    Text("\(Int(remaining))%")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Image(systemName: symbol(pick.kind))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(activeAccent)
                    Text(pick.kind == .wait ? "Wait" : "Quota")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 4)
            .frame(width: closedWingWidth, alignment: .trailing)

            Color.clear
                .frame(width: controller.geometry.hardwareNotchWidth)

            HStack(spacing: 4) {
                if store.settings.showsTimerInMenuBar,
                   let deadline = store.menuBarDeadline {
                    Text(TimeText.compact(deadline.timeIntervalSince(store.now)))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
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

    private var recommendedRemainingPercent: Double? {
        guard let provider = recommendedProvider, provider.updatedAt != nil else { return nil }
        // With the week used up, a full 5-hour window is not usable quota.
        if let weekly = provider.weekly?.effectiveRemaining(at: store.now),
           BurnEngine.verdict(for: provider, now: store.now) == .out {
            return min(weekly, provider.session?.effectiveRemaining(at: store.now) ?? 100)
        }
        if let session = provider.session {
            return session.effectiveRemaining(at: store.now)
        }
        if let weekly = provider.weekly {
            return weekly.effectiveRemaining(at: store.now)
        }
        return nil
    }

    // MARK: - Expanded Notch

    private var expandedContent: some View {
        VStack(spacing: 0) {
            topWingBar
            VStack(alignment: .leading, spacing: 11) {
                notices
                if controller.activeTab == .quotas {
                    quotasBody
                } else {
                    GuardPanel(store: store, monitor: monitor)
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
                Button {
                    withAnimation(.drawer) {
                        controller.activeTab = .quotas
                        store.addProvider()
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(NotchIconButtonStyle())
                .help("Add Provider")
                .accessibilityLabel("Add Provider")

                Button { toggleNotifications() } label: {
                    Image(systemName: store.settings.notificationsEnabled ? "bell.fill" : "bell.slash")
                }
                .buttonStyle(NotchIconButtonStyle(tint: store.settings.notificationsEnabled ? .white : nil))
                .help(store.settings.notificationsEnabled
                    ? "Notifications are on: 5h resets, expiring banked resets, heat and low battery while awake"
                    : "Notifications are off, including heat and low battery alerts")
                .accessibilityLabel("Notifications")

                Menu {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { toggleLaunchAtLogin($0) }
                    ))
                    Toggle("Show Timer in Notch", isOn: Binding(
                        get: { store.settings.showsTimerInMenuBar },
                        set: { store.settings.showsTimerInMenuBar = $0 }
                    ))
                    Toggle("Blur Account Email", isOn: Binding(
                        get: { store.settings.blursAccountEmail },
                        set: { store.settings.blursAccountEmail = $0 }
                    ))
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
                .help("Settings: Launch at Login, notch display and email privacy")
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

    private func tabButton(_ tab: NotchTab) -> some View {
        let isSelected = controller.activeTab == tab
        let guardDotColor: Color? = tab == .macGuard
            ? (monitor.risk != nil ? .danger : monitor.isSleepDisabled ? .warning : monitor.isSoftAwake ? .awake : nil)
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
            NotchBurnBanner(store: store, sync: sync)
            Hairline()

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
                let list = VStack(spacing: 0) {
                    ForEach(Array(enabled.enumerated()), id: \.element.id) { index, provider in
                        if index > 0 {
                            Hairline().padding(.horizontal, 10)
                        }
                        ProviderSection(
                            store: store,
                            sync: sync,
                            provider: provider,
                            isRecommended: store.recommendation.providerID == provider.id
                                && store.recommendation.kind != .wait
                                && store.recommendation.kind != .setUp,
                            onEdit: {
                                withAnimation(.drawer) { store.expandedID = provider.id }
                            }
                        )
                    }
                }
                .padding(.horizontal, -10)

                if enabled.count > 4 {
                    ScrollView { list }
                        .scrollIndicators(.never)
                        .frame(maxHeight: 300)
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

            CompactGuardDock(store: store, monitor: monitor) {
                withAnimation(.drawer) { controller.activeTab = .macGuard }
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
                if let source = provider.source {
                    Pill(text: "Live · \(source.label)", color: provider.accent.color)
                } else {
                    Text("Manual")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Hairline()

            ScrollView {
                ProviderEditor(store: store, sync: sync, provider: provider)
                    .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .frame(maxHeight: 375)
        }
    }

    // MARK: - Inline System Notices

    @ViewBuilder
    private var notices: some View {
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

    private func symbol(_ kind: Recommendation.Kind) -> String {
        switch kind {
        case .useTicket: "ticket.fill"
        case .burnWindow: "flame.fill"
        case .useHealthy: "arrow.right.circle.fill"
        case .wait: "cup.and.saucer.fill"
        case .setUp: "square.and.pencil"
        }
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
                    .font(.system(size: 13.5, weight: .semibold))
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
