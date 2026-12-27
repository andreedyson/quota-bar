import AppKit
import QuotaBarCore

/// The optional menu bar icon. It opens the same panel as the notch.
@MainActor
final class MenuBarIcon: NSObject {
    var onClick: (NSScreen?) -> Void = { _ in }
    private var item: NSStatusItem?

    func update(store: AppStore, monitor: MacMonitor) {
        guard store.settings.placement.showsMenuBarIcon else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        let item = item ?? makeItem()
        let hidden = store.settings.presenting
        let metric = hidden ? DisplayMetric.none : store.settings.menuMetric
        let value = metric.value(store, monitor)
        let risk = monitor.risk != nil
        let sentence = risk ? "Your Mac needs attention" : hidden ? "Presentation mode" : store.recommendation.sentence
        guard let button = item.button else { return }
        button.image = NSImage(
            systemSymbolName: risk ? "exclamationmark.triangle.fill" : hidden ? "eye.slash" : metric.symbol,
            accessibilityDescription: "QuotaBar")
        button.title = value
        button.imagePosition = value.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = value.isEmpty ? sentence : "\(metric.rawValue) \(value) · \(sentence)"
        button.setAccessibilityLabel("QuotaBar, \(button.toolTip ?? sentence)")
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
