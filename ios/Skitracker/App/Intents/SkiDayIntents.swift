import AppIntents
import Foundation

/// Siri und Kurzbefehle (PLAN 3.1 „App Intents“). Laufen ohne App-Erweiterung, also auch mit
/// kostenloser Signatur. Das iPhone 14 hat keinen Action-Button; Kurzbefehle gehen trotzdem
/// über Siri, die Kurzbefehle-App, Rückseite antippen oder den Sperrbildschirm.
/// DEVICE-VERIFY: Siri-Phrasen auf Deutsch.

struct StartSkiDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Skitag starten"
    static let description = IntentDescription("Startet die Aufzeichnung eines Skitags.")
    /// GPS im Hintergrund darf nur aus dem Vordergrund starten.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let tracking = AppEnvironment.live.tracking!
        if tracking.isRecording { return .result(dialog: "Der Skitag läuft schon.") }
        await tracking.start()
        guard tracking.isRecording else {
            let reason = tracking.startBlocker() ?? tracking.errorMessage ?? String(localized: "Öffne die App und versuch es noch einmal.")
            return .result(dialog: "Start fehlgeschlagen: \(reason)")
        }
        return .result(dialog: "Skitag gestartet. Viel Spaß auf der Piste!")
    }
}

struct StopSkiDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Skitag beenden"
    static let description = IntentDescription("Beendet die Aufzeichnung und speichert den Skitag.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let tracking = AppEnvironment.live.tracking!
        guard tracking.isRecording else { return .result(dialog: "Gerade läuft kein Skitag.") }
        let summary = tracking.currentSummary()   // in der Tasche sind die Live-Abschnitte veraltet
        let descent = summary.runs.map(\.descent).reduce(0, +)
        tracking.stop()
        return .result(dialog: "Skitag gespeichert: \(Format.runs(summary.runs.count)), \(Format.altitude(descent)) bergab.")
    }
}

struct SkiDayStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Skitag-Stand"
    static let description = IntentDescription("Sagt, wie viele Abfahrten und Höhenmeter es heute bisher sind.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let tracking = AppEnvironment.live.tracking!
        guard tracking.isRecording else { return .result(dialog: "Gerade läuft kein Skitag.") }
        let m = tracking.metrics
        let runs = tracking.currentSummary().runs
        return .result(dialog: "\(Format.runs(runs.count)), \(Format.altitude(runs.map(\.descent).reduce(0, +))) bergab, Höchsttempo \(Format.speed(m.maxSpeed)).")
    }
}

struct LastRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Letzte Abfahrt"
    static let description = IntentDescription("Sagt Länge, Höhenmeter und Spitze deiner letzten Abfahrt.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let tracking = AppEnvironment.live.tracking!
        guard tracking.isRecording else { return .result(dialog: "Gerade läuft kein Skitag.") }
        guard let text = RunAnnouncement.lastFinished(in: tracking.currentSegments()) else {
            return .result(dialog: "Heute gibt es noch keine fertige Abfahrt.")
        }
        return .result(dialog: "\(text)")
    }
}

struct EmergencyIntent: AppIntent {
    static let title: LocalizedStringResource = "Notfall am Berg"
    static let description = IntentDescription("Zeigt deinen genauen Standort und die Nummer der Pistenrettung.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let router = AppEnvironment.live.router
        router.tab = .today
        router.showsEmergency = true
        return .result()
    }
}

struct SkitrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartSkiDayIntent(),
                    phrases: ["Skitag starten mit \(.applicationName)", "Starte \(.applicationName)",
                              "\(.applicationName) starten"],
                    shortTitle: "Skitag starten", systemImageName: "play.fill")
        AppShortcut(intent: StopSkiDayIntent(),
                    phrases: ["Skitag beenden mit \(.applicationName)", "Beende \(.applicationName)",
                              "\(.applicationName) stoppen"],
                    shortTitle: "Skitag beenden", systemImageName: "stop.fill")
        AppShortcut(intent: SkiDayStatusIntent(),
                    phrases: ["Wie läuft mein Skitag in \(.applicationName)", "\(.applicationName) Stand"],
                    shortTitle: "Skitag-Stand", systemImageName: "figure.skiing.downhill")
        AppShortcut(intent: LastRunIntent(),
                    phrases: ["Wie war meine letzte Abfahrt in \(.applicationName)", "\(.applicationName) letzte Abfahrt"],
                    shortTitle: "Letzte Abfahrt", systemImageName: "stopwatch")
        AppShortcut(intent: EmergencyIntent(),
                    phrases: ["Notfall mit \(.applicationName)", "\(.applicationName) Notfall"],
                    shortTitle: "Notfall", systemImageName: "cross.case.fill")
    }
}
