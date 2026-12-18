package com.greg.skitracker.app

/**
 * Versionsstand der Android-App (eigene Zählung, unabhängig von iOS).
 * Bei JEDEM Commit unter android/ erhöhen: `build` +1, `number` bei neuen Funktionen, `date` und `changes` anpassen,
 * und `versionCode`/`versionName` in app/build.gradle.kts gleich halten.
 * Welcher iOS-Stand portiert ist, steht in SYNC.md im Hauptordner.
 */
object AppVersion {
    const val NUMBER = "0.1"
    const val BUILD = 3
    const val DATE = "18.12.2026"

    /** Was in dieser Version neu ist (kurz, für die Einstellungen). */
    val changes = listOf(
        "Intern: Logik von iOS portiert (Tracking, Abschnitte, Pisten-Zuordnung, Analyse, Speicher, Backup, Kartenstil)",
        "Grundgerüst: drei Tabs (Heute, Berg, Saison) als Platzhalter",
    )

    val display: String get() = "$NUMBER (Build $BUILD)"
}
