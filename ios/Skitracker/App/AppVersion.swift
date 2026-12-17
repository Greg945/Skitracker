import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.5"
    static let build = 14
    static let date = "17.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Automatisch sparen: bei wenig Akku oder im Stromsparmodus auf ein sparsameres Profil, mit Hinweis auf Heute",
        "Akkuverbrauch je eigenem Plan gemessen, Rechenzeit der Fusion in den Einstellungen",
        "Fusion pausiert, wenn das iPhone zu warm ist",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
