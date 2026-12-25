import CoreMotion
import SwiftUI
import UserNotifications

/// „Startklar?“ für den Abend davor: was für einen vollständigen Skitag noch fehlt, und der Weg dorthin.
struct ReadinessView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var input: ReadinessCheck.Input?

    var body: some View {
        PageScroll(spacing: Spacing.m) {
            if let input {
                let check = ReadinessCheck(input)
                header(check)
                let open = check.items.filter { $0.level != .good }, good = check.items.filter { $0.level == .good }
                if !open.isEmpty { rows(open, input).card(padding: Spacing.m) }
                if !good.isEmpty {
                    FoldCard("In Ordnung", summary: "\(good.count)", identifier: "readiness.good", isOpen: open.isEmpty) { rows(good, input) }
                }
                Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                    Label("iOS-Einstellungen für Skitracker", systemImage: "gear")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("readiness.iosSettings")
            }
        }
        .background { AppBackground() }
        .navigationTitle("Startklar?")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) { await collect() }   // auch nach dem Rückweg aus den iOS-Einstellungen
    }

    private func rows(_ items: [ReadinessCheck.Item], _ input: ReadinessCheck.Input) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item, input)
                if item != items.last { Divider().overlay(Theme.stroke) }
            }
        }
    }

    private func header(_ check: ReadinessCheck) -> some View {
        let problems = check.items.count { $0.level == .problem }
        return HStack(spacing: Spacing.m) {
            Image(systemName: Self.symbol(check.worst)).font(.system(size: 34, weight: .bold)).foregroundStyle(Self.color(check.worst))
            VStack(alignment: .leading, spacing: 2) {
                Text(check.worst == .problem ? "Noch nicht startklar" : "Startklar!").appText(.title).foregroundStyle(Theme.textPrimary)
                Text(check.worst == .good ? "Alles passt für den nächsten Skitag."
                     : check.worst == .hint ? "Aufzeichnen klappt, ein paar Dinge könnten besser sein."
                     : problems == 1 ? "Ein Punkt verhindert einen vollständigen Skitag." : "\(problems) Punkte verhindern einen vollständigen Skitag.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("readiness.result")
    }

    private func row(_ item: ReadinessCheck.Item, _ i: ReadinessCheck.Input) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: Self.symbol(item.level)).font(.headline).foregroundStyle(Self.color(item.level)).frame(width: 24)
                .accessibilityLabel(item.level == .good ? "In Ordnung" : item.level == .hint ? "Hinweis" : "Problem")
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.title(item.topic)).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(Self.detail(item, i)).font(.footnote).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("readiness.\(item.topic.rawValue)")
    }

    // MARK: Werte sammeln

    private func collect() async {
        let permissions = environment.permissions, device = UIDevice.current
        permissions.refresh()
        let monitored = device.isBatteryMonitoringEnabled
        device.isBatteryMonitoringEnabled = true
        var new = ReadinessCheck.Input()
        new.location = switch permissions.location {
        case .notDetermined: .notAsked
        case .denied, .restricted: .denied
        case .whenInUse: .whenInUse
        case .always: .always
        }
        new.preciseLocation = permissions.preciseLocation
        new.motionDenied = permissions.motion == .denied || permissions.motion == .restricted
        new.freeSpace = StorageSpace.available()
        new.signatureDays = environment.signature.profile?.daysLeft()
        new.battery = device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil
        new.isCharging = device.batteryState == .charging || device.batteryState == .full
        new.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        new.replayMode = environment.settings.replayFileName != nil
        new.walkingTest = environment.settings.walkingTest
        new.hasMap = environment.defaultResort != nil && environment.storageError == nil
        new.needsExport = environment.autoBackup.needsExport(dayCount: ((try? environment.repository.allDays()) ?? []).count)
        if !monitored, !environment.tracking.isRecording { device.isBatteryMonitoringEnabled = false }
        new.notifications = switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: nil
        case .denied: false
        default: true
        }
        input = new
    }

    // MARK: Texte

    private static func symbol(_ level: ReadinessCheck.Level) -> String {
        switch level {
        case .good: "checkmark.circle.fill"
        case .hint: "info.circle.fill"
        case .problem: "exclamationmark.triangle.fill"
        }
    }

    private static func color(_ level: ReadinessCheck.Level) -> Color {
        switch level {
        case .good: Theme.success
        case .hint: Theme.accent
        case .problem: Theme.danger
        }
    }

    private static func title(_ topic: ReadinessCheck.Topic) -> LocalizedStringKey {
        switch topic {
        case .location: "Standort"
        case .mode: "Echte Sensoren"
        case .storage: "Freier Speicher"
        case .map: "Karte und Datenbank"
        case .signature: "Signatur der App"
        case .battery: "Akku"
        case .notifications: "Mitteilungen"
        case .motion: "Bewegung & Fitness"
        case .restart: "Weiter nach einem Abbruch"
        case .backup: "Kopie deiner Skitage"
        }
    }

    private static func detail(_ item: ReadinessCheck.Item, _ i: ReadinessCheck.Input) -> String {
        let good = item.level == .good
        switch item.topic {
        case .location:
            return switch i.location {
            case .denied: String(localized: "Abgelehnt, es wird nichts aufgezeichnet. iOS-Einstellungen → Standort → Beim Verwenden.")
            case .notAsked: String(localized: "iOS fragt beim ersten Start eines Skitags. Dann „Beim Verwenden der App erlauben“ wählen.")
            case .whenInUse, .always: good ? String(localized: "Erlaubt und genau.")
                : String(localized: "„Genauer Standort“ ist aus, so werden keine Abfahrten erkannt.")
            }
        case .mode:
            return i.replayMode ? String(localized: "Testmodus: Es läuft ein Replay statt der Sensoren. Einstellungen → Entwickler → Testmodus.")
                : i.walkingTest ? String(localized: "„Test beim Gehen“ ist an, der Tag zählt dann nicht. Einstellungen → Entwickler → Testmodus.")
                : String(localized: "Kein Testmodus an.")
        case .storage:
            guard let free = i.freeSpace else { return String(localized: "Unbekannt.") }
            let size = free.formatted(.byteCount(style: .file))
            return good ? String(localized: "\(size) frei.") : String(localized: "Nur \(size) frei. Schaff vor dem Skitag etwas Platz.")
        case .map: return good ? String(localized: "An Bord, geht ohne Netz.") : String(localized: "Fehlt oder lässt sich nicht öffnen. Installiere die App neu, vorher ein Backup machen.")
        case .signature:
            guard let days = i.signatureDays else { return String(localized: "Kein Ablauf gefunden.") }
            return days < 0 ? String(localized: "Abgelaufen. Erneuere sie in SideStore.")
                : days == 0 ? String(localized: "Läuft heute ab. Erneuere sie heute in SideStore, sonst startet die App morgen nicht.")
                : days == 1 ? String(localized: "Läuft morgen ab. Erneuere sie vor dem Skitag in SideStore.")
                : String(localized: "Noch \(days) Tage gültig.")
        case .battery:
            if i.lowPowerMode, !i.isCharging { return String(localized: "Der Stromsparmodus ist an, die App misst dann sparsamer.") }
            guard let level = i.battery else { return String(localized: "Unbekannt.") }
            let percent = Int((level * 100).rounded())
            return i.isCharging ? String(localized: "\(percent) %, lädt gerade.")
                : good ? "\(percent) %" : String(localized: "\(percent) %. Lade vor dem Skitag voll, Kälte kostet zusätzlich.")
        case .notifications:
            return good ? String(localized: "Erlaubt.")
                : i.notifications == nil ? String(localized: "Noch nicht gefragt.")
                : String(localized: "Aus. Dann erfährst du nichts, wenn die Aufzeichnung abbricht oder der letzte Heimweg schließt.")
        case .motion:
            return good ? String(localized: "Nicht gesperrt.") : String(localized: "Abgelehnt. Pausen werden dann später erkannt, das kostet Akku.")
        case .restart:
            return good ? String(localized: "Beendet iOS die App, geht der Skitag von selbst weiter.")
                : String(localized: "Beendet iOS die App, musst du sie selbst wieder öffnen. Einstellungen → Automatik & Sicherheit → „Nach Abbruch weiter aufzeichnen“.")
        case .backup:
            return good ? String(localized: "Aktuell genug.") : String(localized: "Schon lange keine Kopie außerhalb der App. Einstellungen → Skitage sichern.")
        }
    }
}

#Preview {
    NavigationStack { ReadinessView() }.environment(AppEnvironment.preview)
}
