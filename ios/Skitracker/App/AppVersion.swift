import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.6"
    static let build = 15
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Hangneigung des Geländes je Schwung aus dem eingebauten Höhenmodell (offline)",
        "Sensorfusion, Schwunganalyse, Genauigkeitsprofile und Automatisch sparen (Versionen 2.1–2.5) zusammen geprüft",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
