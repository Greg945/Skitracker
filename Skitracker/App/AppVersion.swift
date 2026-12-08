import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "1.2"
    static let build = 3
    static let date = "8.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Sensor-Labor (Einstellungen → Entwickler): jeder Sensor mit Live-Kurven und CSV-Export, Hangneigung, Höhen-Vergleich",
        "Genauere Höhe: absolute Höhe des iPhones korrigiert das Barometer",
        "Fix: falsche Zeiten vom Bewegungssensor und alte GPS-Punkte beim Start",
        "Präzise: GPS im Navigationsmodus, Stoß-Erkennung für den Sturz-Hinweis",
        "Rohdaten jeder Aufzeichnung als Replay (Dateien → Skitracker → Replays)",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
