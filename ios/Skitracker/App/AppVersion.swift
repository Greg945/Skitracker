import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.4"
    static let build = 13
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Schwunganalyse aus der fusionierten Bahn: Dauer, Radius, Kurvenlage, Tempo, Kantenwechsel je Schwung",
        "Links/Rechts-Symmetrie, Rhythmus, Stil; Diagramm und Tabelle, Schwung antippen hebt ihn auf der Karte hervor",
        "Karte der Abfahrt wahlweise nach Tempo oder Kurvenlage eingefärbt; Sprunghöhe aus der Bahn",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
