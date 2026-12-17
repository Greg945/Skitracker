import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.3"
    static let build = 12
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Sensorfusion: GPS, Beschleunigung, Gyroskop und Barometer je Abfahrt zusammengerechnet und geglättet (Technik, Maximal)",
        "Auslöser nach jeder Abfahrt, am Tagesende, beim Laden oder von Hand; Ergebnis bleibt im Backup",
        "Fusionierte Bahn als CSV oder GPX exportieren",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
