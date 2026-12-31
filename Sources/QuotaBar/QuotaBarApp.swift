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
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store: AppStore
    private let monitor = MacMonitor()
    private let sync = UsageSync()
    private let notifier = Notifier()
    private let notch = NotchController()
    private let menuBarIcon = MenuBarIcon()
    private let widgets = DesktopWidgets()
    private let shortcut = GlobalShortcut()
    private var timer: Timer?
    private var isLaunched = false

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
        isLaunched = true
        installEditMenu()

        notch.onOpen = { [weak self] in
            guard let self else { return }
            monitor.refreshAll()
            store.tick()
            monitor.tick(now: store.now, isVisible: true, showingGuard: notch.activeTab == .macGuard, settings: store.settings)
            schedule(every: 1)
        }
        notch.onClose = { [weak self] in
            guard let self else { return }
            store.expandedID = nil
            schedule(every: 5)
        }

        let rootView = NotchRootView(
            store: store,
            monitor: monitor,
            sync: sync,
            notifier: notifier,
            controller: notch,
            quit: { [weak self] in self?.quit() }
        )
        notch.showsWhenClosed = store.settings.placement.showsNotch
        notch.attach(rootView: rootView)
        menuBarIcon.onClick = { [weak self] screen in self?.notch.toggle(on: screen) }
        shortcut.onPress = { [weak self] in
            guard let self else { return }
            // Without a notch to go to, open where the user is looking.
            let pointer = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            notch.toggle(on: store.settings.placement.showsNotch ? nil : pointer)
        }

        store.onChange = { [weak self] previous in
            guard let self else { return }
            notifier.reschedule(for: store.state, now: store.now)
            notifier.sendUsageChanges(from: previous, to: store.state, now: store.now)
            applyDisplaySettings()
        }
        monitor.onPasswordPrompt = { [weak self] isUp in
            guard let self else { return }
            // Stay open behind the password dialog, so the result is visible.
            notch.isPasswordPromptUp = isUp
            if !isUp, notch.isShown {
                notch.bringToFront()
            }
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
        applyDisplaySettings()
        schedule(every: 5)

        if store.isFirstLaunch || CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.notch.open(activate: true)
            }
        }
    }

    /// Opening the app again always shows the panel, even when a crowded menu bar hides the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !notch.isShown { notch.open(activate: true) }
        return false
    }

    private func applyDisplaySettings() {
        notch.showsWhenClosed = store.settings.placement.showsNotch
        widgets.update(store: store, monitor: monitor)
        notch.isShortcutTaken = !shortcut.set(store.settings.shortcut)
        menuBarIcon.update(store: store, monitor: monitor)
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard isLaunched else { return }
        notch.teardown()
        store.flush()
        monitor.stopSoftAwake()
    }

    /// One tick a second only while the notch is open; a fanless Mac should stay idle otherwise.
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
        monitor.tick(now: store.now, isVisible: notch.isShown,
                     showingGuard: notch.isShown && notch.activeTab == .macGuard, settings: store.settings)
        Updates.shared.checkIfDue(enabled: store.settings.autoUpdates, now: store.now)
        sync.tick(store: store, isVisible: notch.isShown)
        menuBarIcon.update(store: store, monitor: monitor)
        if let risk = monitor.newRisk() {
            let stops = store.settings.autoDisablesSoftAwake && monitor.isSoftAwake
            if stops { monitor.stopForSafety(risk) }
            if store.settings.notificationsEnabled { notifier.sendRisk(risk, stoppedSoftAwake: stops) }
        } else if let risk = monitor.risk, store.settings.autoDisablesSoftAwake {
            monitor.stopForSafety(risk)
        }
    }

    private func quit() {
        guard monitor.isSleepDisabled else { return NSApp.terminate(nil) }
        let alert = NSAlert()
        alert.messageText = "Lid-Closed Mode is still on"
        alert.informativeText = "Your Mac will not sleep when you close the lid, even after QuotaBar quits."
        alert.addButton(withTitle: "Restore Normal and Quit")
        alert.addButton(withTitle: "Quit Anyway")
        alert.addButton(withTitle: "Cancel")
        notch.close(force: true)
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { if await monitor.setSleepDisabled(false) { NSApp.terminate(nil) } }
        case .alertSecondButtonReturn: NSApp.terminate(nil)
        default: break
        }
    }

    /// Accessory apps have no main menu, and without an Edit menu ⌘V does nothing in text fields.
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
