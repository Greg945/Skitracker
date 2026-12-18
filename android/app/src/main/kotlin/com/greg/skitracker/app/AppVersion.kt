package com.greg.skitracker.app

/**
 * Versionsstand der Android-App (eigene Zählung, unabhängig von iOS).
 * Bei JEDEM Commit unter android/ erhöhen: `build` +1, `number` bei neuen Funktionen, `date` und `changes` anpassen,
 * und `versionCode`/`versionName` in app/build.gradle.kts gleich halten.
 * Welcher iOS-Stand portiert ist, steht in SYNC.md im Hauptordner.
 */
object AppVersion {
    const val NUMBER = "0.2"
    const val BUILD = 5
    const val DATE = "18.12.2026"

    /** Was in dieser Version neu ist (kurz, für die Einstellungen). */
    val changes = listOf(
        "Handys ohne Barometer: Höhenmeter aus GPS zählen erst ab 8 m Änderung, sonst zählt das GPS-Rauschen mit (bis zu 16 % zu viel)",
        "Erste vollständige Android-Version, portiert vom iPhone-Stand 2.0 (Build 9)",
        "Heute: Skitag aufzeichnen mit Karte, Live-Tempo, Abschnitten, Technik-Analyse, Wetter und Sturz-Hinweis",
        "Saison, Skitage, Abfahrts-Analyse mit Heatmap und Höhenprofil, Rekorde, Pisten-Sammlung, Wartezeiten",
        "Berg: Karte, Pistenplan, Pisten- und Lift-Details",
        "Tag abspielen, Teilen-Bild, Backup (gleiches Format wie iPhone)",
        "Einstellungen: Akku-Profile, Auto-Start per Mitteilung, Auto-Stopp, Testmodus, Sensoren live",
    )

    val display: String get() = "$NUMBER (Build $BUILD)"
}
