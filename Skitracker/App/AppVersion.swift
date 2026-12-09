import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.0"
    static let build = 8
    static let date = "9.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Neues helles Design: gezeichnete Berglandschaft, ruhige Tafeln, Tagesrelief als Erkennungszeichen",
        "Drei Tabs: Heute (Karte mit Live-Tafel), Berg (Pistenplan, Wetter, Sammlung, Wartezeiten), Saison (Tage und Rekorde)",
        "Skitag per Schieber starten, Einstellungen über das Zahnrad",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
