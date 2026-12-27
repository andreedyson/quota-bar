import AppKit
import QuotaBarCore
import SwiftUI

/// The provider's own app icon, taken from the copy installed on this Mac.
/// Nothing trademarked ships with QuotaBar; without the app, a dot in the accent color is shown.
struct ProviderLogo: View {
    let provider: Provider

    var body: some View {
        Group {
            if let icon = Self.icon(for: provider) {
                Image(nsImage: icon).resizable().interpolation(.high)
                    .opacity(provider.isEnabled ? 1 : 0.5)
            } else {
                Circle()
                    .fill(provider.isEnabled ? AnyShapeStyle(provider.accent.color) : AnyShapeStyle(.quaternary))
                    .frame(width: 8, height: 8)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    /// `--no-logos` keeps other companies' artwork out of published screenshots.
    private static let isEnabled = !CommandLine.arguments.contains("--no-logos")

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor private static func icon(for provider: Provider) -> NSImage? {
        guard isEnabled else { return nil }
        for id in appIDs(for: provider) {
            if let hit = cache[id] { return hit }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            cache[id] = icon
            return icon
        }
        return nil
    }

    private static func appIDs(for provider: Provider) -> [String] {
        let claude = ["com.anthropic.claudefordesktop"]
        let codex = ["com.openai.codex", "com.openai.chat"]
        let antigravity = ["com.google.antigravity", "com.google.antigravity-ide"]
        switch provider.source {
        case .claude: return claude
        case .codex: return codex
        case .antigravity: return antigravity
        case nil:
            // Entered by hand: go by the name.
            let name = provider.name.lowercased()
            if provider.preset == .cursor { return ["com.todesktop.230313mzl4w4u92"] }
            if name.contains("claude") { return claude }
            if name.contains("codex") || name.contains("chatgpt") { return codex }
            return name.contains("antigravity") ? antigravity : []
        }
    }
}
