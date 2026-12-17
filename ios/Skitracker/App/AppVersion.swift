import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.1"
    static let build = 10
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Genauigkeitsprofile neu: Akku-Sparer, Ausgewogen, Technik, Maximal und ein eigener Plan mit allen Einzelwerten",
        "Schnellschalter „Maximal für heute“ auf Heute und in den Einstellungen",
        "Technik und Maximal speichern Bewegungs-Rohdaten (50/100 Hz) für die spätere Fusion, mit Speicheranzeige",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
