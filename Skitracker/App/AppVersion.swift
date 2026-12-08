import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "1.3"
    static let build = 5
    static let date = "8.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Technik-Analyse mit Gyroskop: Aufkantwinkel, Kurven, G-Kraft und Sprünge (Flugzeit) je Abfahrt",
        "Karte: eigener Standort mit Blickrichtung, Folgen-Knopf, Weltkarte (offline grob, online genau)",
        "Pistenplan: Standort und Blickrichtung direkt im Plan",
        "Testmodus „Gehen“: Aufzeichnung mit Schwellwerten für Gehtempo (Einstellungen → Testmodus)",
        "Replay „Technik-Demo“ mit Gyroskop-Werten zum Ausprobieren der Technik-Analyse",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
