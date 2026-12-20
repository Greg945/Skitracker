import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "3.0"
    static let build = 20
    static let date = "20.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Neues Design „Kobalt & Violett“: Blau und Lila mit Mint als Kontrast, Sticker, viele Skizzen",
        "Build 20: ruhiger, dünnere Ränder und Schatten, Etiketten ohne Großbuchstaben, weniger große Farbflächen",
        "Vier Tabs mit Unter-Tabs: Heute, Berg, Verlauf (bisher Saison), Profil (neu)",
        "Pisten-Fortschritt in Prozent mit nächster Schwelle und nächster offener Piste",
        "Navigation auf der Piste: Route zu Lift oder Piste, Führung auf Heute",
        "Crew: Kopf an Kopf, Rangliste, Beispielfreund Alex live auf Karte und Pistenplan",
        "Tagesdetail mit Karte und Blatt: Übersicht, Abfahrten, Schwünge, Sprünge, Gebiet",
        "Kacheln mit Mini-Grafiken, Abfahrten als Balken in Pistenfarbe, Rekord-Sticker, Trends, Sprünge als Punkte",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
