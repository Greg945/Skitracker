import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.2"
    static let build = 11
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Kurvenlage live zeitgleich aus Drehrate und Tempo zum selben Moment (vorher Spitze × geglättetes Tempo)",
        "Kurvenradius live auf Heute",
        "Neues Speicherformat der Trackpunkte (Version 3), alte Tage bleiben lesbar",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
