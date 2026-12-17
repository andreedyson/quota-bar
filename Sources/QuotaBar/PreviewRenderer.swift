import AppKit
import QuotaBarCore
import SwiftUI

/// `QuotaBar --render-previews <folder>` writes the popover as PNGs with sample data,
/// so the design can be checked without touching real state.
@MainActor
enum PreviewRenderer {
    static func render(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for scene in Scene.allCases {
                draw(scene, appearance, to: folder.appendingPathComponent("\(scene.rawValue)-\(name).png"))
            }
        }
    }

    private enum Scene: String, CaseIterable { case fresh, busy, editing, warning }

    private static func draw(_ scene: Scene, _ name: NSAppearance.Name, to url: URL) {
        let now = Date(), hour = 3600.0, day = 86400.0
        let store = AppStore(preview: .defaults)
        let monitor = MacMonitor()
        // Claude stays live; the others show the manual state.
        store.update(store.providers[0].id) { p, _ in if scene == .editing { p.source = nil } }
        if scene != .fresh {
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
        }
        monitor.setPreview(
            thermal: scene == .warning ? .serious : .nominal,
            battery: Battery(percent: scene == .warning ? 100 : 78, isPluggedIn: scene == .fresh, isCharging: false), load: scene == .warning ? 12.4 : 2.4,
            sleepDisabled: scene == .warning, softAwakeEndsAt: scene == .busy ? now + 2.2 * hour : nil,
            chip: scene == .warning ? 102 : 48, batteryHeat: scene == .warning ? 45 : 31,
            notes: scene == .warning ? ["Visual Studio Code is using 312% CPU", "Memory is full", "6\u{00A0}GB\u{00A0}disk\u{00A0}left"] : [])
        if scene == .editing { store.expandedID = store.providers[0].id }

        let view = NSHostingView(rootView: PopoverView(
            store: store, monitor: monitor, sync: UsageSync(), notifier: nil, maxListHeight: 620, quit: {}
        ).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: name)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.3)
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
