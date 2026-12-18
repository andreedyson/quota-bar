import AppKit
import QuotaBarCore
import SwiftUI

/// The macOS 27 SDK turns `@State` into a macro whose plugin only ships with Xcode.
/// Naming the property wrapper directly keeps the app buildable with the Command Line Tools.
typealias ViewState = SwiftUI.State

enum Layout {
    static let width: CGFloat = 596
    static let gutter: CGFloat = 16
    static let cardRadius: CGFloat = 14
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    static let warning = Color(light: 0xB25E00, dark: 0xFFB340)
    static let danger = Color(light: 0xC4321F, dark: 0xFF6B5B)
    static let awake = Color(light: 0x1E8E4E, dark: 0x4CD07D)

    static let notchSurface = Color.white.opacity(0.055)
    static let notchSurfaceHover = Color.white.opacity(0.09)
    static let notchBorder = Color.white.opacity(0.09)
}

extension ProviderAccent {
    var color: Color {
        switch self {
        case .terracotta: Color(light: 0xBF5B36, dark: 0xE88B63)
        case .emerald: Color(light: 0x0B8468, dark: 0x3ED4AA)
        case .indigo: Color(light: 0x4453D6, dark: 0x8794FF)
        case .amber: Color(light: 0xA86A00, dark: 0xF5BC4A)
        case .rose: Color(light: 0xBE3A63, dark: 0xF782A6)
        case .graphite: Color(light: 0x5B6068, dark: 0xADB3BD)
        }
    }

    var label: String { rawValue.capitalized }
}

extension Animation {
    static var drawer: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(response: 0.30, dampingFraction: 0.88)
    }

    static var notchOpen: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.84)
    }

    static var notchClose: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeIn(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.94)
    }

    static var notchHover: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: 0.12) : .spring(response: 0.22, dampingFraction: 0.88)
    }
}

struct Hairline: View {
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: max(0.5, 1 / scale))
    }
}

struct VerticalHairline: View {
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(width: max(0.5, 1 / scale))
    }
}

/// Crisp micro circular progress ring used in the collapsed notch wings and metric accents.
struct MicroRing: View {
    var progress: Double // 0...1
    var color: Color
    var size: CGFloat = 14
    var lineWidth: CGFloat = 2.2

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.24), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0.04, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// Small tinted label: the Burn Now badge, ticket pills, status tags.
struct Pill: View {
    var text: String
    var symbol: String?
    var color: Color
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .semibold)) }
            Text(text).font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(height: 19)
        .background(color.opacity(0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.22), lineWidth: 0.5))
        .fixedSize()
    }
}

/// Compact button used for nudges, presets and one-click actions.
struct ChipButtonStyle: ButtonStyle {
    var tint: Color?
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        Chip(configuration: configuration, tint: tint, isSelected: isSelected)
    }

    private struct Chip: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color?
        let isSelected: Bool
        @Environment(\.isEnabled) private var isEnabled
        @ViewState private var isHovering = false

        var body: some View {
            let base = tint ?? .white
            configuration.label
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .padding(.horizontal, 8)
                .frame(height: 23)
                .background(
                    base.opacity(isSelected ? 0.22 : configuration.isPressed ? 0.20 : isHovering ? 0.14 : 0.08),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(base.opacity(isSelected ? 0.30 : 0.08), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isHovering = $0 && isEnabled }
        }
    }
}

/// Sleek circular icon button for the top-right notch wing chrome.
struct NotchIconButtonStyle: ButtonStyle {
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration, tint: tint)
    }

    private struct IconButton: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color?
        @ViewState private var isHovering = false

        var body: some View {
            let color = tint ?? .white
            configuration.label
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(tint ?? (isHovering ? Color.white : Color.white.opacity(0.58)))
                .frame(width: 24, height: 24)
                .background(
                    color.opacity(configuration.isPressed ? 0.20 : isHovering ? 0.11 : 0),
                    in: Circle()
                )
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .contentShape(Circle())
                .onHover { isHovering = $0 }
        }
    }
}

struct FieldStyle: ViewModifier {
    var isInvalid = false
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .frame(height: 25)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isInvalid ? Color.danger : Color.white.opacity(0.12), lineWidth: 1)
            }
    }
}

extension View {
    func quietField(isInvalid: Bool = false) -> some View { modifier(FieldStyle(isInvalid: isInvalid)) }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}
