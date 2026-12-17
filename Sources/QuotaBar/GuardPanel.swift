import AppKit
import QuotaBarCore
import SwiftUI

struct GuardPanel: View {
    let store: AppStore
    let monitor: MacMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 6) {
                healthStrip
                if !monitor.notes.isEmpty {
                    Text(monitor.notes.joined(separator: " · "))
                        .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let risk = monitor.risk { riskBanner(risk) }
            if let note = monitor.safeguardNote {
                HStack {
                    Text(note).font(.system(size: 11)).foregroundStyle(Color.warning)
                    Spacer()
                    Button("OK") { monitor.dismissNote() }.buttonStyle(ChipButtonStyle())
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                softAwake
                presets
            }
            lidMode
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, 13)
    }

    private var healthStrip: some View {
        HStack(spacing: 14) {
            reading(
                "thermometer.medium", monitor.thermal.label, detail: degrees(monitor.chipTemperature),
                color: monitor.thermal >= .serious ? .danger : monitor.thermal == .fair ? .warning : nil,
                help: "Thermal state reported by macOS, and the hottest part of the chip")
            if let battery = monitor.battery {
                reading(
                    batterySymbol(battery), "\(battery.percent)%", detail: degrees(monitor.batteryTemperature),
                    color: (battery.percent < 20 && !battery.isPluggedIn)
                        || (monitor.batteryTemperature ?? 0) >= PowerGuard.hotBattery ? .danger : nil,
                    help: battery.isCharging ? "Charging" : battery.isPluggedIn ? "Plugged in" : "On battery")
            }
            reading(
                "cpu", "Load \(monitor.load.formatted(.number.precision(.fractionLength(1))))", color: nil,
                help: "1-minute load average across \(ProcessInfo.processInfo.activeProcessorCount) cores. \(monitor.memoryDetail)")
            Spacer(minLength: 0)
            Menu {
                Toggle("Turn Off Soft Awake When Hot or Below 20%", isOn: Binding(
                    get: { store.settings.autoDisablesSoftAwake },
                    set: { store.settings.autoDisablesSoftAwake = $0 }))
            } label: {
                Image(systemName: store.settings.autoDisablesSoftAwake ? "shield.lefthalf.filled" : "shield")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 20, height: 18).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Safeguard")
            .accessibilityLabel("Safeguard options")
        }
    }

    private func degrees(_ celsius: Double?) -> String? {
        guard let celsius else { return nil }
        let usesFahrenheit = Locale.current.measurementSystem == .us
        return usesFahrenheit ? "\(Int((celsius * 9 / 5 + 32).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    private func reading(_ symbol: String, _ text: String, detail: String? = nil, color: Color?, help: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color ?? .secondary)
            Text(text).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(color ?? .primary)
            if let detail {
                Text(detail).font(.system(size: 11)).monospacedDigit().foregroundStyle(color ?? .secondary)
            }
        }
        .fixedSize()
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(help): \(text) \(detail ?? "")")
    }

    private func batterySymbol(_ battery: Battery) -> String {
        if battery.isPluggedIn { return "battery.100percent.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func riskBanner(_ risk: PowerRisk) -> some View {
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
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func title(_ name: String, _ detail: String, symbol: String, color: Color?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13)).foregroundStyle(color ?? .secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var softAwake: some View {
        HStack(spacing: 8) {
            title("Soft Awake", "Stays awake while the lid is open",
                  symbol: monitor.isSoftAwake ? "cup.and.saucer.fill" : "cup.and.saucer",
                  color: monitor.isSoftAwake ? .awake : nil)
            Spacer(minLength: 4)
            if monitor.isSoftAwake {
                Pill(text: monitor.softAwakeEndsAt.map { TimeText.countdown($0.timeIntervalSince(store.now)) } ?? "On",
                     color: .awake)
            }
            Toggle("Soft Awake", isOn: Binding(
                get: { monitor.isSoftAwake },
                set: { isOn in
                    guard isOn else { return monitor.stopSoftAwake() }
                    let needsReset = monitor.lastPreset == .untilReset && store.nextSessionReset == nil
                    monitor.startSoftAwake(needsReset ? .oneHour : monitor.lastPreset, nextReset: store.nextSessionReset)
                }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }

    private var presets: some View {
        HStack(spacing: 4) {
            ForEach(MacMonitor.Preset.allCases, id: \.self) { preset in
                let isActive = monitor.activePreset == preset
                Button(preset.rawValue) { monitor.startSoftAwake(preset, nextReset: store.nextSessionReset) }
                    .buttonStyle(ChipButtonStyle(tint: isActive ? .awake : nil, isSelected: isActive))
                    .disabled(preset == .untilReset && store.nextSessionReset == nil)
                    .accessibilityLabel("Soft Awake \(preset.rawValue)")
            }
        }
        .padding(.leading, 28)
    }

    private var lidMode: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                title("Lid-Closed Mode",
                      monitor.isChangingLidMode ? "Waiting for your password…"
                          : monitor.isSleepDisabled ? "System sleep is off (awake)" : "Sleeps when closed (normal)",
                      symbol: "laptopcomputer", color: monitor.isSleepDisabled ? .warning : nil)
                Spacer(minLength: 4)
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
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    .tint(.warning)
                    .disabled(monitor.isChangingLidMode)
            }
            .help("Runs pmset -a disablesleep with your admin password, like the awake and normal aliases")
            if let error = monitor.lidModeError {
                Text(error).font(.system(size: 11)).foregroundStyle(Color.danger)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 28)
            }
        }
    }
}
