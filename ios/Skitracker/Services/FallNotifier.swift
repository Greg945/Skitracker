import Foundation
import UserNotifications

/// Mitteilung „Alles in Ordnung?“ nach einem wahrscheinlichen Sturz, falls die App im
/// Hintergrund läuft. Antippen öffnet die App mit Notrufnummern und Standort.
enum FallNotifier {
    static let id = "fall.hint"

    static func notify(_ alert: FallDetector.Alert) {
        let content = UNMutableNotificationContent()
        content.title = "Alles in Ordnung?"
        content.body = "Skitracker hat einen abrupten Halt erkannt. Tippe hier, wenn du Hilfe brauchst."
        content.sound = .defaultCritical
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    static func clear() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }

    /// Ein Freund aus der Crew hat nach einem abrupten Halt nicht geantwortet.
    static func notify(friend: String, time: Date) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(friend) meldet sich nicht")
        content.body = String(localized: "Um \(time.formatted(date: .omitted, time: .shortened)) abrupt angehalten und nicht auf „Alles in Ordnung?“ geantwortet. Ruf kurz an. Der Ort steht auf der Karte.")
        content.sound = .defaultCritical
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: "friend.fall.\(friend).\(Int(time.timeIntervalSince1970))", content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
