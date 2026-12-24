import Carbon.HIToolbox
import QuotaBarCore

/// A system-wide shortcut. Carbon hot keys need no Accessibility permission, unlike event monitors.
@MainActor
final class GlobalShortcut {
    var onPress: () -> Void = {}
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var current = OpenShortcut.off

    /// False when macOS refuses the shortcut, for example because another app owns it.
    func set(_ shortcut: OpenShortcut) -> Bool {
        if shortcut == current { return shortcut == .off || hotKey != nil }
        current = shortcut
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let (key, modifiers) = Self.codes(shortcut) else { return true }
        installHandler()
        let id = EventHotKeyID(signature: 0x51_42_41_52, id: 1) // "QBAR"
        return RegisterEventHotKey(
            UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    private static func codes(_ shortcut: OpenShortcut) -> (key: Int, modifiers: Int)? {
        switch shortcut {
        case .controlOptionQ: (kVK_ANSI_Q, controlKey | optionKey)
        case .controlOptionU: (kVK_ANSI_U, controlKey | optionKey)
        case .controlOptionCommandQ: (kVK_ANSI_Q, controlKey | optionKey | cmdKey)
        case .off: nil
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            // Carbon delivers hot keys on the main thread.
            MainActor.assumeIsolated {
                Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue().onPress()
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
