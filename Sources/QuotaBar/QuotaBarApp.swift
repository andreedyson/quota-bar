import AppKit
import QuotaBarCore
import SwiftUI

@main
enum QuotaBarApp {
    @MainActor static func main() {
        // Writing to a tool that already quit must not take the app down.
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--render-previews"), arguments.count > flag + 1 {
            PreviewRenderer.render(to: URL(fileURLWithPath: arguments[flag + 1]))
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store: AppStore
    private let monitor = MacMonitor()
    private let sync = UsageSync()
    private let notifier = Notifier()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastLabel: String?

    override init() {
        // Lets a test run use a throwaway folder instead of the real data.
        let custom = ProcessInfo.processInfo.environment["QUOTABAR_STATE_DIR"]
        store = AppStore(file: custom.map { StateFile(directory: URL(fileURLWithPath: $0)) } ?? .standard)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        installEditMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "QuotaBar"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self

        store.onChange = { [weak self] in
            guard let self else { return }
            notifier.reschedule(for: store.state, now: store.now)
            updateStatusItem()
        }
        monitor.onPasswordPrompt = { [weak self] isUp in
            guard let self else { return }
            // Stay open behind the password dialog, so the result is visible.
            popover.behavior = isUp ? .applicationDefined : .transient
            if !isUp, popover.isShown {
                NSApp.activate()
                popover.contentViewController?.view.window?.makeKey()
            }
            updateStatusItem()
        }
        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.monitor.refreshAll()
                self?.tick()
            }
        }
        monitor.refreshAll()
        notifier.reschedule(for: store.state, now: store.now)
        tick()
        schedule(every: 5)
        if CommandLine.arguments.contains("--open") {
            // The status item needs a moment to get its place in the menu bar.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showPopover() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard statusItem != nil else { return }
        store.flush()
        monitor.stopSoftAwake()
    }

    /// One tick a second only while the popover is open; a fanless Mac should stay idle otherwise.
    private func schedule(every interval: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        store.tick()
        monitor.tick(now: store.now, isVisible: popover.isShown)
        sync.tick(store: store, isVisible: popover.isShown)
        if let risk = monitor.newRisk() {
            let stops = store.settings.autoDisablesSoftAwake && monitor.isSoftAwake
            if stops { monitor.stopForSafety(risk) }
            if store.settings.notificationsEnabled { notifier.sendRisk(risk, stoppedSoftAwake: stops) }
        } else if let risk = monitor.risk, store.settings.autoDisablesSoftAwake {
            monitor.stopForSafety(risk)
        }
        updateStatusItem()
    }

    // MARK: Menu bar item

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let time = store.settings.showsTimerInMenuBar
            ? store.menuBarDeadline.map { TimeText.compact($0.timeIntervalSince(store.now)) } : nil
        let key = "\(time ?? "")|\(monitor.isSoftAwake)|\(monitor.isSleepDisabled)|\(monitor.risk != nil)"
        guard key != lastLabel else { return }
        lastLabel = key

        let image = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "QuotaBar")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        image?.isTemplate = true
        button.image = image

        let title = NSMutableAttributedString()
        if let time {
            title.append(NSAttributedString(string: " \(time)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            ]))
        }
        if monitor.isAwake {
            // Amber when lid-closed sleep is off or something needs attention, green for Soft Awake.
            let color: NSColor = monitor.isSleepDisabled || monitor.risk != nil ? .systemOrange : .systemGreen
            title.append(NSAttributedString(string: " ●", attributes: [
                .font: NSFont.systemFont(ofSize: 8), .foregroundColor: color, .baselineOffset: 1.5,
            ]))
        }
        button.imagePosition = title.length == 0 ? .imageOnly : .imageLeading
        button.attributedTitle = title
        button.toolTip = monitor.isSleepDisabled ? "QuotaBar: Lid-Closed Mode is on" : "QuotaBar"
    }

    // MARK: Popover

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil) } else { showPopover() }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        monitor.refreshAll()
        store.tick()
        let screenHeight = (button.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        let root = PopoverView(
            store: store, monitor: monitor, sync: sync, notifier: notifier,
            maxListHeight: max(220, screenHeight - 310), quit: { [weak self] in self?.quit() })
        let controller = NSHostingController(rootView: root)
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        controller.view.window?.makeKey()
        // Do not open with a focus ring on the first row; Tab still starts from the top.
        DispatchQueue.main.async { controller.view.window?.makeFirstResponder(nil) }
        schedule(every: 1)
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        store.expandedID = nil
        schedule(every: 5)
    }

    private func quit() {
        guard monitor.isSleepDisabled else { return NSApp.terminate(nil) }
        let alert = NSAlert()
        alert.messageText = "Lid-Closed Mode is still on"
        alert.informativeText = "Your Mac will not sleep when you close the lid, even after QuotaBar quits."
        alert.addButton(withTitle: "Restore Normal and Quit")
        alert.addButton(withTitle: "Quit Anyway")
        alert.addButton(withTitle: "Cancel")
        popover.performClose(nil)
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { if await monitor.setSleepDisabled(false) { NSApp.terminate(nil) } }
        case .alertSecondButtonReturn: NSApp.terminate(nil)
        default: break
        }
    }

    /// Menu bar apps have no main menu, and without an Edit menu ⌘V does nothing in text fields.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(item)
        NSApp.mainMenu = main
    }
}
