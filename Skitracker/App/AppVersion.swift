import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "1.4"
    static let build = 6
    static let date = "8.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Eigener Schalter „Technik-Analyse“ direkt in den Einstellungen (spart Akku, wenn aus)",
        "Sprünge als violette Punkte mit Flugzeit auf der Heatmap-Karte der Abfahrt",
        "Skitage löschen: im Verlauf wischen, lange drücken, „Bearbeiten“ oder im Tagesdetail (mit Rückfrage)",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
