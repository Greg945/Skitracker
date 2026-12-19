import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.6"
    static let build = 16
    static let date = "19.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Karte nach Kurvenlage zeigt die ganze Bahn (kurze Stücke wurden verschluckt)",
        "Status der Fusion für VoiceOver als eine Zeile, Tests am iPhone stabiler",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
