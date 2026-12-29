import Foundation
import UserNotifications

/// Mitteilung „<Name> hat dich gefilmt“: Ein Clip für die KI-Technikanalyse ist über die Crew angekommen. Antippen öffnet ihn.
nonisolated enum ClipNotifier {
    static let categoryID = "coach.clip"
    static let clipKey = "clip"

    static func notify(_ id: String, name: String?) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(name ?? String(localized: "Jemand")) hat dich gefilmt")
        content.body = String(localized: "Tippe hier, um den Clip anzusehen und auszuwerten.")
        content.sound = .default
        content.categoryIdentifier = categoryID
        content.userInfo = [clipKey: id]
        let request = UNNotificationRequest(identifier: "\(categoryID).\(id)", content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
