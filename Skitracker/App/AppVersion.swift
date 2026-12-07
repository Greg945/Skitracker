import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "1.1"
    static let build = 2
    static let date = "7.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Fahrten während der Aufnahme ansehen (Heute → Bisherige Fahrten)",
        "Alle Karten lassen sich verschieben und zoomen, auch die Heatmap",
        "Versionsnummer in den Einstellungen",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
