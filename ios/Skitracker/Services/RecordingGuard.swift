import CoreLocation
import Foundation
import UserNotifications

/// Passt auf, dass eine laufende Aufzeichnung nicht unbemerkt abreißt (iOS beendet Apps im Hintergrund, z. B. wenn der
/// Speicher knapp wird). Zwei Netze:
///
/// 1. **Neustart durch iOS:** Mit Standort „Immer“ weckt die Überwachung größerer Ortswechsel (Mobilfunkzellen, kaum
///    Strom) die beendete App, `AppEnvironment.launch()` setzt den Tag fort. Das normale GPS allein kann das nicht.
/// 2. **Mitteilung:** Solange aufgezeichnet wird, liegt eine Mitteilung bereit, die alle paar Minuten weiter nach hinten
///    geschoben wird. Läuft die App nicht mehr, schiebt sie niemand, und sie erscheint.
///
/// DEVICE-VERIFY: Neustart im Hintergrund nach Speicherdruck, keine Fehlmeldung in langen Pausen.
@MainActor
final class RecordingGuard {
    static let notificationID = "recording.interrupted"
    /// Die Mitteilung kommt so lange nach dem letzten Lebenszeichen, s.
    static let silence: TimeInterval = 20 * 60
    /// So oft wird sie verschoben, s.
    static let renewInterval: TimeInterval = 5 * 60

    private let manager = CLLocationManager()
    private var renewed = Date.distantPast
    private var isActive = false

    /// Aufzeichnung beginnt oder wird fortgesetzt.
    func begin() {
        isActive = true
        renewed = .distantPast
        if manager.authorizationStatus == .authorizedAlways, CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        pulse()
    }

    /// Lebenszeichen während der Aufzeichnung.
    func pulse(now: Date = .now) {
        guard isActive, now.timeIntervalSince(renewed) >= Self.renewInterval else { return }
        renewed = now
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Aufzeichnung unterbrochen")
        content.body = String(localized: "Skitracker zeichnet seit etwa 20 Minuten nichts mehr auf. Öffne die App, dann geht dein Skitag weiter.")
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Self.silence, repeats: false)
        // Gleiche Kennung: ersetzt die vorige.
        let request = UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// Aufzeichnung beendet. Auch beim App-Start ohne laufenden Tag aufrufen: Die Überwachung gilt über App-Starts hinweg
    /// und würde die App sonst weiter wecken.
    func end() {
        isActive = false
        manager.stopMonitoringSignificantLocationChanges()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }

    /// Der Standort wurde während der Aufzeichnung abgeschaltet oder ungenau gestellt.
    static func notifyLocationLost(_ problem: PermissionsService.LocationProblem) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Skitag ohne Standort")
        content.body = problem == .denied
            ? String(localized: "Der Standort ist abgeschaltet. Bis du ihn wieder erlaubst, wird nichts aufgezeichnet.")
            : String(localized: "„Genauer Standort“ ist aus. Bis du ihn wieder einschaltest, werden keine Abfahrten erkannt.")
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "recording.location", content: content, trigger: nil)) }
    }

    /// Der Auto-Stopp hat den Tag beendet. Ohne Mitteilung merkt es niemand, der noch weiterfährt.
    static func notifyAutoStop(_ reason: AutoStopRule.Reason) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Skitag beendet")
        content.body = switch reason {
        case .leftResort: String(localized: "Du bist nicht mehr im Skigebiet, der Tag ist gespeichert. Fährst du noch weiter? Dann starte ihn neu.")
        case .idleInAfternoon: String(localized: "Seit 45 Minuten keine Bewegung, der Tag ist gespeichert. Fährst du noch weiter? Dann starte ihn neu.")
        case .forgotten: String(localized: "Seit 4 Stunden keine Bewegung. Der Tag ist gespeichert, die Aufzeichnung ist aus.")
        }
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "recording.autoStop", content: content, trigger: nil)) }
    }

    /// Der Skitag ist wohl vorbei, aber niemand hat ihn beendet.
    static func notifyStillRunning() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Dein Skitag läuft noch")
        content.body = String(localized: "Fertig für heute? Öffne Skitracker und beende ihn, das spart Akku.")
        content.sound = .default
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "recording.stillRunning", content: content, trigger: nil)) }
    }

    /// Fragt einmal nach Mitteilungen, beim ersten Skitag: Ohne sie kämen Sturz-Hinweis, Heimweg-Erinnerung und die
    /// Warnung vor einer abgerissenen Aufzeichnung in der Jackentasche nie an.
    static func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }
}
