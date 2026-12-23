import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "3.5"
    static let build = 29
    static let date = "23.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "Build 29: Sonne: nachts kein Wolken-Hinweis mehr, Sonnendauer als „3 h 40 min“",
        "Build 28: Live-Crew: Freunde per QR-Code oder Link einladen und euch gegenseitig live auf Karte und Pistenplan sehen, auch mit Android, ohne Konto und verschlüsselt",
        "Build 27: Zeitregler für die Sonne: auf „Pisten sonnig“ tippen, Uhrzeit schieben und sehen, welche Pisten dann in der Sonne liegen",
        "Build 26: Sonne auf den Pisten: Karte und Pistenplan zeigen, wo gerade die Sonne scheint (mit Bergschatten, offline); Piste antippen zeigt die Sonnenzeiten",
        "Build 25: Video der Piste im Pisten-Detail (YouTube, nur der passende Ausschnitt, braucht Internet)",
        "Build 24: Schwungradius und Kurvenlage genauer; reagiert das Barometer nicht, beginnt die nächste Aufnahme gleich mit GPS-Höhe",
        "Build 23: Schwünge genauer (Kurvenlage, Radius, Dauer), weil die fusionierte Bahn gleichmäßig 25 Punkte pro Sekunde hat",
        "Build 22: ohne Barometer zählen Pausen keine Höhenmeter mehr, Umschalten der Höhe ganz ohne Sprung",
        "Höhe: Barometer wird gegen das GPS geprüft; reagiert es nicht (z. B. in der Tasche), kommt die Höhe aus dem GPS",
        "Apples absolute Höhe springt beim Neukalibrieren und zählt nicht mehr in Profil und Höhenmeter",
        "Lift, Abfahrt und Sensorstart an der Bergstation funktionieren auch ohne brauchbares Barometer",
        "Tag nachträglich geprüft: Höhe vor dem Umschalten und GPS-Strecken geglättet, Hinweis im Tagesdetail",
        "Fusion: Barometer nur, wenn plausibel; keine Höhentreppe beim Umstecken; Geländemodell auf der Abfahrt",
        "Sensoren live: Höhenquelle und k (Barometer/GPS)",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
