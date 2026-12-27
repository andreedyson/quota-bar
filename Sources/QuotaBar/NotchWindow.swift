import AppKit
import Observation
import SwiftUI

/// Measured geometry of the MacBook notch (or a centered top-edge fallback on non-notched displays).
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var visibleFrame: CGRect
    var hardwareNotchWidth: CGFloat
    var hardwareNotchHeight: CGFloat
    var hasHardwareNotch: Bool

    static let preview = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
        visibleFrame: CGRect(x: 0, y: 0, width: 1470, height: 918),
        hardwareNotchWidth: 184,
        hardwareNotchHeight: 34,
        hasHardwareNotch: true
    )

    @MainActor
    static func current(on preferred: NSScreen? = nil) -> NotchGeometry {
        let screen = preferred ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return .preview }

        let safeTop = screen.safeAreaInsets.top
        let hasNotch = safeTop > 0
        let menuBarHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        let notchHeight = hasNotch ? safeTop : max(30, menuBarHeight > 0 ? menuBarHeight : 32)

        var notchWidth: CGFloat = 184
        if hasNotch,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let gap = screen.frame.width - left.width - right.width
            if gap >= 120, gap <= 280 {
                notchWidth = gap
            }
        }

        return NotchGeometry(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            hardwareNotchWidth: notchWidth,
            hardwareNotchHeight: notchHeight,
            hasHardwareNotch: hasNotch
        )
    }

    var expandedWidth: CGFloat {
        min(552, max(480, screenFrame.width - 48))
    }

    var expandedCanvasWidth: CGFloat {
        expandedWidth + 48
    }

    var expandedCanvasHeight: CGFloat {
        min(640, max(440, visibleFrame.height - 40))
    }

    func closedFrame(width: CGFloat, height: CGFloat) -> CGRect {
        let paddedWidth = width + 4
        let paddedHeight = height + 2
        return CGRect(
            x: round(screenFrame.midX - paddedWidth / 2),
            y: round(screenFrame.maxY - paddedHeight),
            width: paddedWidth,
            height: paddedHeight
        )
    }

    var expandedFrame: CGRect {
        CGRect(
            x: round(screenFrame.midX - expandedCanvasWidth / 2),
            y: round(screenFrame.maxY - expandedCanvasHeight),
            width: expandedCanvasWidth,
            height: expandedCanvasHeight
        )
    }
}

/// Concave-ear Dynamic Notch silhouette that merges seamlessly into the MacBook top bezel.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let topR = min(topCornerRadius, rect.height / 2, rect.width / 4)
        let botR = min(bottomCornerRadius, rect.height / 2, (rect.width - topR * 2) / 2)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Left concave ear flaring out into the top bezel
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR, y: rect.minY + topR),
            control: CGPoint(x: rect.minX + topR, y: rect.minY)
        )
        // Left side down to bottom-left corner
        path.addLine(to: CGPoint(x: rect.minX + topR, y: rect.maxY - botR))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR + botR, y: rect.maxY),
            control: CGPoint(x: rect.minX + topR, y: rect.maxY)
        )
        // Bottom edge
        path.addLine(to: CGPoint(x: rect.maxX - topR - botR, y: rect.maxY))
        // Bottom-right corner
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topR, y: rect.maxY - botR),
            control: CGPoint(x: rect.maxX - topR, y: rect.maxY)
        )
        // Right side up to right concave ear
        path.addLine(to: CGPoint(x: rect.maxX - topR, y: rect.minY + topR))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - topR, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

/// Non-activating borderless floating panel anchored above the menu bar over the MacBook notch.
final class NotchPanel: NSPanel {
    var allowsKeyFocus = false

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }
}

enum NotchTab: String, CaseIterable {
    case quotas = "Quotas"
    case macGuard = "Guard"
}

@MainActor @Observable
final class NotchController {
    var isExpanded = false
    var isHoveringClosed = false
    var activeTab: NotchTab = .quotas
    var geometry: NotchGeometry

    var isShortcutTaken = false

    /// Off when only the menu bar icon is shown.
    @ObservationIgnored var showsWhenClosed = true {
        didSet {
            guard showsWhenClosed != oldValue, !isExpanded, shrinkTask == nil else { return }
            if showsWhenClosed { panel?.orderFrontRegardless() } else { panel?.orderOut(nil) }
        }
    }
    @ObservationIgnored var isDragging = false
    @ObservationIgnored private var ignoresHoverUntil = Date.distantPast
    @ObservationIgnored var isPasswordPromptUp = false
    @ObservationIgnored var onOpen: () -> Void = {}
    @ObservationIgnored var onClose: () -> Void = {}

    @ObservationIgnored private var panel: NotchPanel?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var shrinkTask: Task<Void, Never>?
    @ObservationIgnored private var globalClickMonitor: Any?
    @ObservationIgnored private var localKeyMonitor: Any?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var lastClosedWidth: CGFloat = 290

    init(geometry: NotchGeometry? = nil) {
        self.geometry = geometry ?? .current()
    }

    var isShown: Bool { isExpanded }

    func attach<Content: View>(rootView: Content) {
        let initialFrame = geometry.closedFrame(width: lastClosedWidth, height: geometry.hardwareNotchHeight)
        let panel = NotchPanel(contentRect: initialFrame)
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        if showsWhenClosed { panel.orderFrontRegardless() }
        self.panel = panel

        installObservers()
    }

    func updateClosedWidth(_ width: CGFloat) {
        guard abs(width - lastClosedWidth) > 1 else { return }
        lastClosedWidth = width
        guard !isExpanded, shrinkTask == nil, let panel else { return }
        panel.setFrame(geometry.closedFrame(width: width, height: geometry.hardwareNotchHeight), display: true)
    }

    func handleHoverChanged(_ hovering: Bool) {
        if hovering {
            closeTask?.cancel()
            closeTask = nil
            if !isExpanded {
                guard Date() > ignoresHoverUntil else { return }
                withAnimation(.notchHover) { isHoveringClosed = true }
                openTask?.cancel()
                openTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(220))
                    guard !Task.isCancelled else { return }
                    self?.open(activate: false)
                }
            }
        } else {
            openTask?.cancel()
            openTask = nil
            if !isExpanded {
                withAnimation(.notchHover) { isHoveringClosed = false }
            } else {
                scheduleHoverClose()
            }
        }
    }

    /// `takesKeys` gives the panel the keyboard while the app in front stays active, as Spotlight does.
    func open(activate: Bool = true, takesKeys: Bool = false, on screen: NSScreen? = nil) {
        openTask?.cancel()
        openTask = nil
        closeTask?.cancel()
        closeTask = nil
        shrinkTask?.cancel()
        shrinkTask = nil

        if let panel {
            geometry = .current(on: screen)
            panel.allowsKeyFocus = true
            panel.setFrame(geometry.expandedFrame, display: true)
            panel.orderFrontRegardless()
            if activate {
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKey()
            } else if takesKeys {
                panel.makeKey()
            }
        }

        if !isExpanded {
            onOpen()
            withAnimation(.notchOpen) {
                isHoveringClosed = false
                isExpanded = true
            }
        }
    }

    func close(force: Bool = false) {
        openTask?.cancel()
        openTask = nil
        closeTask?.cancel()
        closeTask = nil

        guard isExpanded else { return }
        if isPasswordPromptUp && !force { return }
        isDragging = false

        withAnimation(.notchClose) {
            isExpanded = false
            isHoveringClosed = false
        }

        panel?.allowsKeyFocus = false
        panel?.makeFirstResponder(nil)

        shrinkTask?.cancel()
        shrinkTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled, let self, !self.isExpanded else { return }
            // It may have opened on another display.
            self.geometry = .current()
            self.panel?.setFrame(
                self.geometry.closedFrame(width: self.lastClosedWidth, height: self.geometry.hardwareNotchHeight),
                display: true
            )
            self.restoreClosedWindow()
            self.shrinkTask = nil
            self.onClose()
        }
    }

    /// Reordering the window is what hands the keyboard back to the app in front.
    private func restoreClosedWindow() {
        guard let panel, panel.isKeyWindow || !showsWhenClosed else { return }
        // The pointer may rest on the notch; its return must not reopen the panel.
        ignoresHoverUntil = Date() + 0.3
        panel.orderOut(nil)
        if showsWhenClosed { panel.orderFrontRegardless() }
    }

    func toggle(on screen: NSScreen? = nil) {
        guard !isPasswordPromptUp else { return }
        if isExpanded { close() } else { open(activate: false, takesKeys: true, on: screen) }
    }

    func endDrag() {
        isDragging = false
        if let panel, !panel.frame.contains(NSEvent.mouseLocation) { scheduleHoverClose() }
    }

    func bringToFront() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.allowsKeyFocus = true
        panel.makeKeyAndOrderFront(nil)
    }

    func teardown() {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        openTask?.cancel()
        closeTask?.cancel()
        shrinkTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }

    private func scheduleHoverClose() {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, let self else { return }
            if self.shouldStayOpen { return }
            self.close()
        }
    }

    /// Keep the notch open while typing in a text field, running an admin prompt, or browsing a menu.
    private var shouldStayOpen: Bool {
        if isPasswordPromptUp || isDragging || NSApp.modalWindow != nil { return true }
        if let responder = panel?.firstResponder, responder is NSTextView { return true }
        // If a SwiftUI Menu or NSPopUpButton is currently tracking, don't yank the panel away.
        if NSApp.windows.contains(where: { $0 != panel && $0.isVisible && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue }) {
            return true
        }
        return false
    }

    private func installObservers() {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isExpanded, !self.isPasswordPromptUp else { return }
                self.close()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isExpanded else { return event }
            if event.keyCode == 53 { // Escape
                if self.panel?.firstResponder is NSTextView {
                    self.panel?.makeFirstResponder(nil)
                } else {
                    self.close(force: true)
                }
                return nil
            }
            return event
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.repositionForScreenChange()
            }
        }
    }

    private func repositionForScreenChange() {
        geometry = .current()
        guard let panel else { return }
        let frame = isExpanded
            ? geometry.expandedFrame
            : geometry.closedFrame(width: lastClosedWidth, height: geometry.hardwareNotchHeight)
        panel.setFrame(frame, display: true)
    }
}
