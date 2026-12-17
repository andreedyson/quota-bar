import AppKit
import QuotaBarCore
import SwiftUI

/// The macOS 27 SDK turns `@State` into a macro whose plugin only ships with Xcode.
/// Naming the property wrapper directly keeps the app buildable with the Command Line Tools.
typealias ViewState = SwiftUI.State

enum Layout {
    static let width: CGFloat = 400
    static let gutter: CGFloat = 16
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
}

extension ProviderAccent {
    var color: Color {
        switch self {
        case .terracotta: Color(light: 0xBF5B36, dark: 0xE58A63)
        case .emerald: Color(light: 0x0B8468, dark: 0x3CC9A3)
        case .indigo: Color(light: 0x4453D6, dark: 0x8592FF)
        case .amber: Color(light: 0xA86A00, dark: 0xF0B545)
        case .rose: Color(light: 0xBE3A63, dark: 0xF57FA2)
        case .graphite: Color(light: 0x5B6068, dark: 0xA7ADB7)
        }
    }

    var label: String { rawValue.capitalized }
}

struct Hairline: View {
    @Environment(\.displayScale) private var scale
    var body: some View {
        Rectangle().fill(.separator).frame(height: max(0.5, 1 / scale))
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
            Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .frame(height: 19)
        .background(color.opacity(0.14), in: Capsule())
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
            let base = tint ?? .primary
            configuration.label
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
                .padding(.horizontal, 8)
                .frame(height: 23)
                .background(
                    base.opacity(isSelected ? 0.2 : configuration.isPressed ? 0.18 : isHovering ? 0.12 : 0.07),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isHovering = $0 && isEnabled }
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
            .frame(height: 24)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isInvalid ? Color.danger : .primary.opacity(0.1), lineWidth: 1)
            }
    }
}

extension View {
    func quietField(isInvalid: Bool = false) -> some View { modifier(FieldStyle(isInvalid: isInvalid)) }
}
