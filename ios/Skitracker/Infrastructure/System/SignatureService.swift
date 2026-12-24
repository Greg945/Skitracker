import Foundation
import UserNotifications

/// Ablauf der App-Signatur: liest das Profil aus dem App-Paket und plant eine Erinnerung
/// einen Tag vorher (nur wenn Mitteilungen erlaubt sind). Im Simulator gibt es kein Profil.
/// DEVICE-VERIFY: Sideloadly legt `embedded.mobileprovision` ins Paket.
@MainActor
final class SignatureService {
    let profile: ProvisioningProfile?

    init(bundle: Bundle = .main, arguments: [String] = ProcessInfo.processInfo.arguments) {
        // Für UI-Tests: `-signatureDaysLeft N` täuscht ein Profil vor, das in N Tagen abläuft.
        if let i = arguments.firstIndex(of: "-signatureDaysLeft"), i + 1 < arguments.count,
           let days = Int(arguments[i + 1]) {
            profile = ProvisioningProfile(name: "Test", expirationDate: .now.addingTimeInterval(Double(days) * 86_400))
            return
        }
        profile = bundle.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap(ProvisioningProfile.init(data:))
    }

    static let reminderID = "signature.expiry"

    /// Plant die Erinnerung neu (einen Tag vor Ablauf, 18 Uhr). Ohne Mitteilungs-Erlaubnis passiert nichts.
    func scheduleReminder() async {
        guard let profile else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Self.reminderID])
        let calendar = Calendar.current
        guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: profile.expirationDate),
              let fire = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: dayBefore),
              fire > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Skitracker läuft morgen ab"
        content.body = "WLAN an, LocalDevVPN verbinden, dann SideStore → My Apps → Refresh All. Sonst startet die App nicht mehr."
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.reminderID, content: content, trigger: trigger))
    }
}

/// Hinweis-Text für die Oberfläche.
extension ProvisioningProfile {
    var warningText: String {
        switch daysLeft() {
        case ..<0: "Die App-Signatur ist abgelaufen. Erneuere sie in SideStore → My Apps → Refresh All."
        case 0: "Die App-Signatur läuft heute ab. Erneuere sie in SideStore → My Apps → Refresh All."
        case 1: "Die App-Signatur läuft morgen ab. Erneuere sie in SideStore → My Apps → Refresh All."
        case let d: "Die App-Signatur läuft in \(d) Tagen ab. Erneuere sie in SideStore → My Apps → Refresh All."
        }
    }
}
