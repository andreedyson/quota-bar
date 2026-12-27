import AppKit
import QuotaBarCore
import SwiftUI

extension DisplayMetric {
    var symbol: String {
        switch self {
        case .quota, .none: "gauge.with.dots.needle.67percent"
        case .timer: "timer"
        case .cpu: "cpu"
        case .ram: "memorychip"
        case .disk: "internaldrive"
        case .battery: "battery.75percent"
        case .down: "arrow.down"
        case .up: "arrow.up"
        }
    }

    @MainActor func value(_ store: AppStore, _ monitor: MacMonitor, short: Bool = false) -> String {
        switch self {
        case .quota: store.pickRemaining.map { "\(Int($0))%" } ?? "—"
        case .timer: store.menuBarDeadline.map { TimeText.compact($0.timeIntervalSince(store.now)) } ?? "—"
        case .cpu: Readout.percent(monitor.cpu)
        case .ram: Readout.percent(monitor.ram?.fraction)
        case .disk: Readout.percent(monitor.disk?.fraction)
        case .battery: monitor.battery.map { "\($0.percent)%" } ?? "—"
        case .down: Readout.speed(monitor.traffic?.down, short: short)
        case .up: Readout.speed(monitor.traffic?.up, short: short)
        case .none: ""
        }
    }
}

/// Desktop-level panels share live readings with the notch and disappear when QuotaBar quits.
@MainActor
final class DesktopWidgets {
    private var panels = [String: NSPanel]()

    func update(store: AppStore, monitor: MacMonitor) {
        let settings = store.settings
        for health in [false, true] {
            let key = health ? "Mac Health" : "Quota"
            guard !settings.presenting && (health ? settings.healthWidget : settings.quotaWidget) else {
                panels[key]?.orderOut(nil)
                continue
            }
            if let panel = panels[key] {
                if !panel.isVisible { panel.orderFrontRegardless() }
                continue
            }
            let screen = NSScreen.main?.visibleFrame ?? .zero
            let rect = NSRect(x: screen.minX + 20, y: screen.maxY - (health ? 316 : 162), width: 244, height: 138)
            let panel = WidgetPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
            panel.title = key
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.isMovableByWindowBackground = true
            panel.contentView = NSHostingView(rootView: DesktopCard(health: health, store: store, monitor: monitor))
            panel.setFrameAutosaveName("QuotaBar \(key)")
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
                panel.setFrame(rect, display: true)
            }
            panels[key] = panel
            panel.orderFrontRegardless()
        }
    }
}

private final class WidgetPanel: NSPanel {
    override func mouseDown(with event: NSEvent) { performDrag(with: event) }
}

struct DesktopCard: View {
    let health: Bool
    let store: AppStore
    let monitor: MacMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !store.settings.presenting {
                Label(health ? "Mac health" : "Quota left", systemImage: health ? "desktopcomputer" : "gauge.with.dots.needle.67percent")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                if health {
                    HStack(spacing: 16) {
                        ForEach([DisplayMetric.cpu, .ram, .disk], id: \.self) { metric in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(metric.value(store, monitor)).font(.system(size: 19, weight: .semibold))
                                Text(metric == .disk ? "Storage" : metric.rawValue).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Text("↓ \(Readout.speed(monitor.traffic?.down))   ↑ \(Readout.speed(monitor.traffic?.up))")
                        .foregroundStyle(.secondary)
                } else {
                    let rows = store.state.visibleProviders
                    if rows.isEmpty { Text("No visible providers") }
                    ForEach(rows.prefix(3)) { p in
                        let value = p.updatedAt == nil ? nil : [p.session, p.weekly].compactMap { $0?.effectiveRemaining(at: store.now) }.min()
                        HStack {
                            MicroRing(progress: (value ?? 0) / 100, color: p.accent.color, size: 11)
                            Text(p.name).lineLimit(1)
                            Spacer()
                            Text(value.map { "\(Int($0))%" } ?? "—").fontWeight(.semibold)
                        }
                    }
                }
            }
        }
        .font(.system(size: 12)).monospacedDigit()
        .padding(16).frame(width: 244, height: 138, alignment: .topLeading)
        .background(Color.black.opacity(0.81), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.notchBorder))
        .preferredColorScheme(.dark)
        .allowsHitTesting(false)
    }
}
