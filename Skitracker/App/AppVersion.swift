import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "1.5"
    static let build = 7
    static let date = "8.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Technik live auf „Heute“: Aufkantwinkel mit Zeiger, Links/Rechts, G-Kraft, dazu max. Winkel, Kurven und Sprünge des Tages",
        "Kurzes Abzeichen und Vibration bei jedem Sprung",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
