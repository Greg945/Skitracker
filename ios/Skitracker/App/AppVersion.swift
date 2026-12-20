import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "3.1"
    static let build = 21
    static let date = "20.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Höhe: Barometer wird gegen das GPS geprüft; reagiert es nicht (z. B. in der Tasche), kommt die Höhe aus dem GPS",
        "Apples absolute Höhe springt beim Neukalibrieren und zählt nicht mehr in Profil und Höhenmeter",
        "Lift, Abfahrt und Sensorstart an der Bergstation funktionieren auch ohne brauchbares Barometer",
        "Tag nachträglich geprüft: Höhe vor dem Umschalten und GPS-Strecken geglättet, Hinweis im Tagesdetail",
        "Fusion: Barometer nur, wenn plausibel; keine Höhentreppe beim Umstecken; Geländemodell auf der Abfahrt",
        "Sensoren live: Höhenquelle und k (Barometer/GPS)",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
