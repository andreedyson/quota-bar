import Foundation

public enum DisplayMetric: String, Codable, CaseIterable, Sendable {
    case quota = "Quota Left", timer = "Reset Timer", cpu = "CPU", ram = "RAM", disk = "Storage Used"
    case battery = "Battery", down = "Download", up = "Upload", none = "Off"
}

/// Where QuotaBar lives while its panel is closed.
public enum AppPlacement: String, Codable, CaseIterable, Sendable {
    case notch, menuBar, both

    public var showsNotch: Bool { self != .menuBar }
    public var showsMenuBarIcon: Bool { self != .notch }

    public var label: String {
        switch self {
        case .notch: "Notch"
        case .menuBar: "Menu Bar Icon"
        case .both: "Both"
        }
    }
}

/// Opens or closes the panel from any app. A short list keeps clear of the common system shortcuts.
public enum OpenShortcut: String, Codable, CaseIterable, Sendable {
    case controlOptionQ, controlOptionU, controlOptionCommandQ, off

    public var label: String {
        switch self {
        case .controlOptionQ: "⌃⌥Q"
        case .controlOptionU: "⌃⌥U"
        case .controlOptionCommandQ: "⌃⌥⌘Q"
        case .off: "Off"
        }
    }
}

public enum Reorder {
    /// The row a dragged row should land on: the furthest one whose middle the pointer has passed.
    /// `middles` lists the rows from top to bottom.
    public static func target(dragging id: UUID, pointerY: Double, middles: [(id: UUID, y: Double)]) -> UUID? {
        guard let start = middles.firstIndex(where: { $0.id == id }) else { return nil }
        return middles[..<start].first { $0.y > pointerY }?.id
            ?? middles[(start + 1)...].last { $0.y < pointerY }?.id
    }
}

extension AppState {
    /// Moves a provider into another one's place; the rows between them shift by one.
    public mutating func moveProvider(_ id: UUID, to target: UUID) {
        guard id != target, let from = providers.firstIndex(where: { $0.id == id }),
              let to = providers.firstIndex(where: { $0.id == target }) else { return }
        providers.insert(providers.remove(at: from), at: to)
    }
}
