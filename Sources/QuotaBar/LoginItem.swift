import Foundation
import ServiceManagement

/// Wraps macOS's native Login Items registration (`SMAppService.mainApp`).
@MainActor
enum LoginItem {
    static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static var status: SMAppService.Status {
        guard isBundledApp else { return .notRegistered }
        return SMAppService.mainApp.status
    }

    static var isEnabled: Bool { status == .enabled }
    static var needsApproval: Bool { status == .requiresApproval }

    /// Registers or unregisters QuotaBar as a login item. Returns an error message only if macOS rejects it.
    static func setEnabled(_ enable: Bool) -> String? {
        guard isBundledApp else { return "Run QuotaBar from /Applications to enable Launch at Login." }
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
