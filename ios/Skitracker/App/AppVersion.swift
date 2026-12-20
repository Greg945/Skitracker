import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "2.7"
    static let build = 18
    static let date = "20.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Fusion: kurze Stücke beim Umstecken (Hand → Tasche) fehlen nicht mehr in der Bahn",
        "Fusion startet auch in Fahrt (Sessellift, Sensoren erst beim Losfahren, nach dem Umstecken)",
        "Technik: Sensoren starten schon an der Bergstation",
        "Live-Kurvenlage wird nach der ersten fusionierten Abfahrt angeglichen (Oberkörper dreht nur teilweise mit)",
        "Gegenprobe der Kurvenlage aus der IMU, Kurvenlage gegen die Hangneigung",
        "Entwickler: Fusion A/B an echten Abfahrten vergleichen",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
