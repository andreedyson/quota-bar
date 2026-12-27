import AppKit
import QuotaBarCore
import SwiftUI

/// Clean, hairline-divided Mac Guard dashboard rendered directly on the obsidian notch surface.
struct GuardPanel: View {
    let store: AppStore
    let monitor: MacMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            telemetryStrip

            ResourcePanel(store: store, monitor: monitor)
            if !monitor.notes.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill").font(.system(size: 10))
                    Text(monitor.notes.joined(separator: " · "))
                        .font(.system(size: 11)).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.warning)
            }

            if let risk = monitor.risk {
                RiskBanner(risk: risk)
            }

            if let note = monitor.safeguardNote {
                HStack {
                    Text(note).font(.system(size: 11)).foregroundStyle(Color.warning)
                    Spacer()
                    Button("OK") { monitor.dismissNote() }.buttonStyle(ChipButtonStyle())
                }
            }

            Hairline()

            softAwakeSection

            Hairline()

            lidModeSection
        }
    }

    private var telemetryStrip: some View {
        HStack(spacing: 14) {
            reading(
                "thermometer.medium", monitor.thermal.label, detail: Self.degrees(monitor.chipTemperature),
                color: monitor.thermal >= .serious ? .danger : monitor.thermal == .fair ? .warning : nil,
                help: "Thermal state reported by macOS, and the hottest part of the chip"
            )
            if let battery = monitor.battery {
                reading(
                    Self.batterySymbol(battery), "\(battery.percent)%", detail: Self.degrees(monitor.batteryTemperature),
                    color: (battery.percent < 20 && !battery.isPluggedIn)
                        || (monitor.batteryTemperature ?? 0) >= PowerGuard.hotBattery ? .danger : nil,
                    help: battery.isCharging ? "Charging" : battery.isPluggedIn ? "Plugged in" : "On battery"
                )
            }
            reading(
                "cpu", "Load \(monitor.load.formatted(.number.precision(.fractionLength(1))))", color: nil,
                help: "1-minute load average across \(ProcessInfo.processInfo.activeProcessorCount) cores. \(monitor.memoryDetail)"
            )
            Spacer(minLength: 4)
            safeguardMenu
        }
        .padding(.vertical, 2)
    }

    private func reading(_ symbol: String, _ text: String, detail: String? = nil, color: Color?, help: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color ?? Color.white.opacity(0.5))
            Text(text).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(color ?? .white)
            if let detail {
                Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(color ?? .secondary)
            }
        }
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(help): \(text) \(detail ?? "")")
    }

    private var safeguardMenu: some View {
        Menu {
            Toggle("Turn Off Soft Awake When Hot or Below 20%", isOn: Binding(
                get: { store.settings.autoDisablesSoftAwake },
                set: { store.settings.autoDisablesSoftAwake = $0 }))
        } label: {
            Image(systemName: store.settings.autoDisablesSoftAwake ? "shield.lefthalf.filled" : "shield")
                .font(.system(size: 12))
                .foregroundStyle(store.settings.autoDisablesSoftAwake ? Color.awake : Color.white.opacity(0.55))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Safeguard: auto-disable Soft Awake when hot or battery is low")
        .accessibilityLabel("Safeguard options")
    }

    private var softAwakeSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: monitor.isSoftAwake ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(monitor.isSoftAwake ? Color.awake : Color.white.opacity(0.6))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Soft Awake")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Stays awake while the lid is open")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if monitor.isSoftAwake {
                    Pill(
                        text: monitor.softAwakeEndsAt.map { TimeText.countdown($0.timeIntervalSince(store.now)) } ?? "On",
                        color: .awake
                    )
                }
                Toggle("Soft Awake", isOn: Binding(
                    get: { monitor.isSoftAwake },
                    set: { isOn in
                        guard isOn else { return monitor.stopSoftAwake() }
                        let needsReset = monitor.lastPreset == .untilReset && store.nextSessionReset == nil
                        monitor.startSoftAwake(needsReset ? .oneHour : monitor.lastPreset, nextReset: store.nextSessionReset)
                    }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.awake)
                    .labelsHidden()
            }

            HStack(spacing: 5) {
                ForEach(MacMonitor.Preset.allCases, id: \.self) { preset in
                    let isActive = monitor.activePreset == preset
                    Button(preset.rawValue) { monitor.startSoftAwake(preset, nextReset: store.nextSessionReset) }
                        .buttonStyle(ChipButtonStyle(tint: isActive ? .awake : nil, isSelected: isActive))
                        .disabled(preset == .untilReset && store.nextSessionReset == nil)
                        .accessibilityLabel("Soft Awake \(preset.rawValue)")
                }
            }
            .padding(.leading, 27)
        }
    }

    private var lidModeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(monitor.isSleepDisabled ? Color.warning : Color.white.opacity(0.6))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lid-Closed Mode")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(
                        monitor.isChangingLidMode ? "Waiting for your password…"
                            : monitor.isSleepDisabled ? "System sleep is off (awake)" : "Sleeps when closed (normal)"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 6)
                if monitor.isChangingLidMode {
                    ProgressView().controlSize(.mini)
                } else if monitor.isSleepDisabled {
                    Pill(text: "Won't sleep", symbol: "exclamationmark.triangle.fill", color: .warning)
                }
                Toggle("Lid-Closed Mode", isOn: Binding(
                    get: { monitor.isSleepDisabled },
                    set: { isOn in
                        NSApp.activate()
                        Task { await monitor.setSleepDisabled(isOn) }
                    }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(.warning)
                    .labelsHidden()
                    .disabled(monitor.isChangingLidMode)
            }
            .help("Runs pmset -a disablesleep with your admin password, like the awake and normal aliases")

            if let error = monitor.lidModeError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 27)
            }
        }
    }

    static func degrees(_ celsius: Double?) -> String? {
        guard let celsius else { return nil }
        let usesFahrenheit = Locale.current.measurementSystem == .us
        return usesFahrenheit ? "\(Int((celsius * 9 / 5 + 32).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    static func batterySymbol(_ battery: Battery) -> String {
        if battery.isPluggedIn { return "battery.100percent.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

/// Compact danger banner shared between the Quotas dock and the Guard tab.
struct RiskBanner: View {
    let risk: PowerRisk

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
            Group {
                switch risk {
                case .heat: Text("Your Mac is hot and can't sleep. Keep it out of the bag.")
                case .hotBattery: Text("The battery is hot and your Mac can't sleep. Let it cool down.")
                case .lowBattery(let percent): Text("Battery is at \(percent)% and your Mac can't sleep.")
                }
            }
            .font(.system(size: 11, weight: .medium)).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.danger)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.danger.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Borderless one-line live Mac health & quick awake footer pinned at the bottom of the Quotas tab.
struct CompactGuardDock: View {
    let store: AppStore
    let monitor: MacMonitor
    var openGuard: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if let risk = monitor.risk {
                RiskBanner(risk: risk)
            }
            Hairline()
            HStack(spacing: 12) {
                Button(action: openGuard) {
                    HStack(spacing: 12) {
                        dockReading(
                            "thermometer.medium",
                            GuardPanel.degrees(monitor.chipTemperature) ?? monitor.thermal.label,
                            color: monitor.thermal >= .serious ? .danger : monitor.thermal == .fair ? .warning : nil
                        )
                        if let battery = monitor.battery {
                            dockReading(
                                GuardPanel.batterySymbol(battery),
                                "\(battery.percent)%",
                                color: (battery.percent < 20 && !battery.isPluggedIn)
                                    || (monitor.batteryTemperature ?? 0) >= PowerGuard.hotBattery ? .danger : nil
                            )
                        }
                        dockReading("cpu", "Load \(monitor.load.formatted(.number.precision(.fractionLength(1))))", color: nil)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open Mac Guard")

                Spacer(minLength: 8)

                if monitor.isSleepDisabled {
                    Button(action: openGuard) {
                        Pill(text: "Lid-Closed On", symbol: "exclamationmark.triangle.fill", color: .warning)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    if monitor.isSoftAwake {
                        monitor.stopSoftAwake()
                    } else {
                        let needsReset = monitor.lastPreset == .untilReset && store.nextSessionReset == nil
                        monitor.startSoftAwake(needsReset ? .oneHour : monitor.lastPreset, nextReset: store.nextSessionReset)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: monitor.isSoftAwake ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 10, weight: .semibold))
                        Text(
                            monitor.isSoftAwake
                                ? (monitor.softAwakeEndsAt.map { TimeText.countdown($0.timeIntervalSince(store.now)) } ?? "Awake")
                                : "Soft Awake"
                        )
                    }
                }
                .buttonStyle(ChipButtonStyle(tint: monitor.isSoftAwake ? .awake : nil, isSelected: monitor.isSoftAwake))
                .help(monitor.isSoftAwake ? "Turn off Soft Awake" : "Keep Mac awake while lid is open")
            }
            .padding(.top, 2)
        }
    }

    private func dockReading(_ symbol: String, _ text: String, color: Color?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10.5))
                .foregroundStyle(color ?? Color.white.opacity(0.45))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color ?? Color.white.opacity(0.75))
        }
        .fixedSize()
    }
}
