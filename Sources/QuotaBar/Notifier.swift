import Foundation
import QuotaBarCore
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private static let sessionLead: TimeInterval = 15 * 60
    private static let ticketLead: TimeInterval = 2 * 3600

    /// The notification center aborts the process when there is no app bundle (`swift run`).
    private let center: UNUserNotificationCenter? =
        Bundle.main.bundleIdentifier == nil ? nil : .current()

    override init() {
        super.init()
        center?.delegate = self
    }

    func requestPermission() async -> Bool {
        guard let center else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every scheduled reminder. The system delivers them even if QuotaBar quits.
    func reschedule(for state: AppState, now: Date) {
        guard let center else { return }
        center.removeAllPendingNotificationRequests()
        guard state.settings.notificationsEnabled, !state.settings.presenting else { return }
        for provider in state.providers where provider.isEnabled && provider.updatedAt != nil {
            if provider.notifyOnRefill != false, let date = provider.availableAgain(now: now) {
                add("available-\(provider.id)", at: date, now: now,
                    title: "\(provider.name) quota reset", body: "Your quota should be available again.")
            }
            if let session = provider.session, let reset = session.resetsAt {
                let detail = session.remaining >= 1
                    ? "\(Int(session.remaining))% is still unused." : "A fresh window is coming."
                add("session-\(provider.id)", at: reset - Self.sessionLead, now: now,
                    title: "\(provider.name) resets in 15 minutes", body: detail)
            }
            for ticket in provider.tickets {
                guard let expiry = ticket.expiresAt else { continue }
                add("ticket-\(ticket.id)", at: expiry - Self.ticketLead, now: now,
                    title: "\(provider.name) banked reset expires in 2 hours",
                    body: "Use it now or lose it.")
            }
        }
    }

    func sendUsageChanges(from old: AppState, to state: AppState, now: Date) {
        guard state.settings.notificationsEnabled, !state.settings.presenting else { return }
        for provider in state.visibleProviders {
            guard let before = old.providers.first(where: { $0.id == provider.id }) else { continue }
            let changes = provider.crossedLevels(since: before, now: now)
            guard !changes.isEmpty else { continue }
            let message = changes.map { kind in
                "\(provider.label(kind)) · \(Int(provider[kind]?.remaining ?? 0))% left"
            }.joined(separator: "   ")
            center?.add(UNNotificationRequest(identifier: "low-\(provider.id)",
                content: content("\(provider.name) quota is running low", message), trigger: nil))
        }
    }

    func sendRisk(_ risk: PowerRisk, stoppedSoftAwake: Bool) {
        let title: String
        switch risk {
        case .heat(let level): title = "Your Mac is hot (\(level.label))"
        case .hotBattery: title = "Your Mac's battery is hot"
        case .lowBattery(let percent): title = "Battery at \(percent)% while awake"
        }
        let body = stoppedSoftAwake
            ? "Soft Awake was turned off." : "It is still being kept awake. Take it out of the bag or let it sleep."
        center?.add(UNNotificationRequest(
            identifier: "risk", content: content(title, body), trigger: nil))
    }

    private func add(_ id: String, at date: Date, now: Date, title: String, body: String) {
        let delay = date.timeIntervalSince(now)
        guard delay > 0 else { return }
        center?.add(UNNotificationRequest(
            identifier: id, content: content(title, body),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
    }

    private func content(_ title: String, _ body: String) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
