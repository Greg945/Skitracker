import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.0"
    static let build = 9
    static let date = "18.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Intern: Projekt liegt jetzt im Ordner ios/ (gemeinsames Repo mit der Android-Version), in der App ändert sich nichts",
        "Neues helles Design: gezeichnete Berglandschaft, ruhige Tafeln, Tagesrelief als Erkennungszeichen",
        "Drei Tabs: Heute (Karte mit Live-Tafel), Berg (Pistenplan, Wetter, Sammlung, Wartezeiten), Saison (Tage und Rekorde)",
        "Skitag per Schieber starten, Einstellungen über das Zahnrad",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
