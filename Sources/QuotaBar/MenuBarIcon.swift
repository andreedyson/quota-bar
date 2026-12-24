import AppKit
import QuotaBarCore

/// The optional menu bar icon. It opens the same panel as the notch.
@MainActor
final class MenuBarIcon: NSObject {
    var onClick: (NSScreen?) -> Void = { _ in }
    private var item: NSStatusItem?

    func update(store: AppStore, hasRisk: Bool) {
        guard store.settings.placement.showsMenuBarIcon else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        let item = item ?? makeItem()
        let percent = store.settings.showsPercentInMenuBar ? store.pickRemaining.map { "\(Int($0))%" } : nil
        let sentence = hasRisk ? "Your Mac needs attention" : store.recommendation.sentence
        guard let button = item.button else { return }
        button.image = NSImage(
            systemSymbolName: hasRisk ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.67percent",
            accessibilityDescription: "QuotaBar")
        button.title = percent ?? ""
        button.imagePosition = percent == nil ? .imageOnly : .imageLeading
        button.toolTip = sentence
        button.setAccessibilityLabel(["QuotaBar", percent.map { "\($0) left" }, sentence].compactMap { $0 }.joined(separator: ", "))
    }

    private func makeItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        self.item = item
        return item
    }

    @objc private func clicked() { onClick(item?.button?.window?.screen) }
}
