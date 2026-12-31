import AppKit
import QuotaBarCore
import SwiftUI

/// `QuotaBar --render-previews <folder>` writes the notch UI as PNGs with sample data,
/// so the design can be checked without touching real state.
@MainActor
enum PreviewRenderer {
    static func render(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scene in Scene.allCases {
            draw(scene, to: folder.appendingPathComponent("notch-\(scene.rawValue).png"))
        }
    }

    private enum Scene: String, CaseIterable {
        case empty, connected, closed, busy, pinned, editing, insights, compact, presenting, macGuard, warning
    }

    private static func draw(_ scene: Scene, to url: URL) {
        let now = Date(), hour = 3600.0, day = 86400.0
        let store = AppStore(preview: .defaults)
        let monitor = MacMonitor()
        let sync = UsageSync()
        let controller = NotchController(geometry: .preview)

        store.update(store.providers[0].id) { p, _ in if scene == .editing { p.source = nil } }
        store.update(store.providers[0].id) { p, now in
            p.session = scene == .warning ? QuotaWindow(remaining: 31, resetsAt: now + 3 * hour)
                : QuotaWindow(remaining: 61, resetsAt: now + 0.97 * hour)
            p.weekly = QuotaWindow(remaining: 44, resetsAt: now + 3 * day + 4.2 * hour)
            p.tickets = [ResetTicket(expiresAt: now + (scene == .warning ? 3 : 60) * hour)]
            p.updatedAt = now
        }
        store.update(store.providers[1].id) { p, now in
            p.session = QuotaWindow(remaining: 8, resetsAt: scene == .warning ? now - 5 : now + 2.24 * hour)
            p.weekly = QuotaWindow(remaining: 12, resetsAt: now + 4.4 * day)
            p.updatedAt = now
        }
        store.update(store.providers[2].id) { p, now in
            p.weekly = QuotaWindow(remaining: 83, resetsAt: now + 5 * day)
            p.updatedAt = now
        }

        if scene == .empty {
            for p in store.providers {
                store.update(p.id) { item, _ in
                    item.updatedAt = nil
                    item.tickets = []
                    item.session = nil
                    item.weekly = nil
                }
                sync.setPreviewUnavailable(for: p.id)
            }
        } else if scene == .connected {
            store.update(store.providers[1].id) { p, now in
                p.session = nil
                p.weekly = QuotaWindow(remaining: 52, resetsAt: now + 5 * day + 15 * hour)
            }
            store.update(store.providers[2].id) { p, now in
                p.session = QuotaWindow(remaining: 100, resetsAt: now + 5 * hour)
            }
        } else {
            sync.setPreview(account: "you@example.com", for: store.providers[2].id)
        }

        monitor.setPreview(
            thermal: scene == .warning ? .serious : .nominal,
            battery: Battery(percent: scene == .warning ? 100 : 78, isPluggedIn: false, isCharging: false),
            load: scene == .warning ? 12.4 : 2.4,
            sleepDisabled: scene == .warning,
            softAwakeEndsAt: scene == .busy || scene == .closed ? now + 2.2 * hour : nil,
            chip: scene == .warning ? 102 : 48,
            batteryHeat: scene == .warning ? 45 : 31,
            notes: scene == .warning ? ["Visual Studio Code is using 312% CPU", "Memory is full", "6\u{00A0}GB\u{00A0}disk\u{00A0}left"] : []
        )

        controller.isExpanded = (scene != .closed)
        controller.activeTab = (scene == .macGuard || scene == .warning) ? .macGuard : .quotas
        if scene == .pinned {
            store.togglePin(store.providers[1].id)
            store.update(store.providers[2].id) { p, now in p.weekly = QuotaWindow(remaining: 1, resetsAt: now + 2 * day) }
            store.addProvider()
            store.expandedID = nil
        }
        if scene == .editing || scene == .insights { store.expandedID = store.providers[0].id }
        if scene == .insights {
            store.showsInsights = true
            store.settings.notificationsEnabled = true
            store.update(store.providers[0].id) { p, now in
                p.monthlyUSD = 20
                p.codingSession = CodingSession(start: now - 2200)
                p.codingSession?.usage.session = 12
                p.history = [22, 57, 42, 12, 71, 54, 39].enumerated().map { i, amount in
                    var entry = UsageDay(date: Calendar.current.startOfDay(for: now - Double(6 - i) * day))
                    entry.usage.session = Double(amount)
                    return entry
                }
            }
        }
        if scene == .compact { store.settings.compact = true }
        if scene == .presenting { store.settings.presenting = true }

        let canvasWidth: CGFloat = scene == .closed ? 480 : 620
        let canvasHeight: CGFloat = switch scene {
        case .closed: 110
        case .compact: 250
        case .presenting: 160
        case .editing: 600
        case .pinned: 520
        case .empty, .connected, .busy, .macGuard, .insights: 460
        case .warning: 500
        }

        let previewBackdrop = ZStack(alignment: .top) {
            // Subtle desktop wallpaper + translucent menu bar strip so the concave notch ears are visible.
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.21, blue: 0.30), Color(red: 0.09, green: 0.12, blue: 0.18)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: NotchGeometry.preview.hardwareNotchHeight)
            NotchRootView(
                store: store, monitor: monitor, sync: sync, notifier: nil,
                controller: controller, quit: {}
            )
        }
        .frame(width: canvasWidth, height: canvasHeight)

        let view = NSHostingView(rootView: previewBackdrop)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        window.setContentSize(CGSize(width: canvasWidth, height: canvasHeight))
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.35)
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
