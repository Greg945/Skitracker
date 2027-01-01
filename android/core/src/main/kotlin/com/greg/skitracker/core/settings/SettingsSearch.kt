package com.greg.skitracker.core.settings

import java.text.Normalizer

/**
 * Alles, was die Suche in den Einstellungen findet (wie `SettingsSearch.swift`). Einträge der Hauptseite erscheinen als
 * echte Zeile (Schalter direkt bedienbar), Einträge von Unterseiten als Link dorthin.
 * Neue Einstellungen immer hier eintragen, sonst findet die Suche sie nicht.
 */
enum class SettingsItem(val title: String, private val keywords: String, val page: Page? = null, val developer: Boolean = false) {
    // Hauptseite
    UPDATE("Nach Update suchen", "aktualisieren neue version apk installieren"),
    READINESS("Startklar?", "prüfen vorbereitung berechtigung standort erlaubnis check bereit"),
    POWER("Genauigkeit & Akku", "batterie strom verbrauch gps profil genauigkeit"),
    AUTOMATION("Automatik & Sicherheit", "automatisch start stopp sturz sicherheit"),
    RATING_REMINDER("Nach Sternen fragen", "bewerten bewertung piste mitteilung sperrbildschirm rating erinnerung"),
    RUN_VOICE("Abfahrt im Lift ansagen", "sprache stimme kopfhörer vorlesen spitze"),
    HOME_BASE("Zuhause ist", "heimweg ischgl samnaun kappl see unterkunft"),
    HOME_REMINDER("An den Heimweg erinnern", "mitteilung letzter lift nach hause"),
    NAVIGATION_VOICE("Navi spricht", "ansage sprache stimme navigation"),
    SUN_WEATHER("Sonnige Pisten mit Wetter", "wolken nebel bewölkung bewölkt sonne schatten vorhersage karte"),
    MAP_ONLINE("Weltkarte online", "karte offline internet daten"),
    AUTO_BACKUP("Automatisches Backup", "backup sicherung downloads kopie"),
    BACKUP("Skitage sichern", "backup export import einspielen kopie sicherung wiederherstellen google drive gpx andere app slopes ski tracks übernehmen"),
    // Stehen unter Berg → Übersicht, die Suche findet sie trotzdem
    BAND("Huawei Band", "band-test anzeige handgelenk tempo armband uhr gadgetbridge schienbein zweiter sensor bewegung"),
    COACH("KI-Technikanalyse", "video filmen gemini helium schwung lehrer fehler tipps"),
    BAROMETER("Barometer benutzen", "entwickler höhe höhenmeter luftdruck gps sensor", developer = true),
    SENSOR_LAB("Sensor-Labor", "entwickler phyphox kurven csv gyroskop beschleunigung hangneigung", developer = true),
    SENSORS_LIVE("Sensoren live", "entwickler rohwerte messwerte gps barometer", developer = true),
    REPLAY_DIAGNOSTICS("Replay-Diagnose", "entwickler abspielen test", developer = true),
    FUSION_COMPARE("Fusion A/B", "entwickler vergleich gyroskop", developer = true),
    TEST_MODE("Testmodus", "entwickler gehen replay spaziergang", developer = true),
    REPLAY_CHECK("Auswertung prüfen", "entwickler selbsttest sollwerte replay erkennung vergleich", developer = true),
    DETECTION_LAB("Erkennung ausprobieren", "entwickler schwellwerte regler abfahrt lift falsch erkannt tuning", developer = true),
    LOGS("Protokolle", "entwickler protokoll log ereignisse abbruch beendet", developer = true),
    WHATS_NEW("Was ist neu", "version build nummer info neuerungen änderungen"),
    SOURCES("Quellen und Lizenzen", "openstreetmap openskimap karte impressum"),
    // Unterseiten
    MOTION_ANALYSIS("Technik-Analyse", "aufkantwinkel sprünge kurven gyroskop schwünge", Page.POWER),
    MAXIMUM_TODAY("Maximal für heute", "akku genau höchste", Page.POWER),
    PROFILES("Akku-Sparer, Ausgewogen, Technik, Maximal", "profil akku batterie genauigkeit gps", Page.POWER),
    CUSTOM_PLAN("Benutzerdefiniert", "eigener plan profil hertz", Page.POWER),
    THROTTLE_IN_LIFT("GPS im Lift drosseln", "akku sparen", Page.POWER),
    AUTO_PAUSE("Auto-Pause", "stillstand hütte akku", Page.POWER),
    AUTO_SAVE("Automatisch sparen", "wenig akku energiesparmodus stromsparmodus", Page.POWER),
    RAW_STORAGE("Speicher und Rohdaten löschen", "speicherplatz replays aufräumen", Page.POWER),
    AUTO_START("Auto-Start im Skigebiet", "automatisch starten standort", Page.AUTOMATION),
    AUTO_STOP("Auto-Stopp", "automatisch beenden", Page.AUTOMATION),
    FALL_HINT("Sturz-Hinweis", "unfall hilfe notfall crew freunde", Page.AUTOMATION),
    RESUME_AFTER_CRASH("Nach Abbruch weiter aufzeichnen", "absturz neustart standort immer beendet", Page.AUTOMATION),
    WALKING_TEST("Test beim Gehen", "testmodus spaziergang zu fuß", Page.TEST, developer = true),
    REPLAY_SOURCE("Datenquelle", "replay testmodus sensoren abspielen", Page.TEST, developer = true),
    RECORD_RAW("Rohdaten mitschreiben", "replay testmodus sensoren aufzeichnen", Page.TEST, developer = true);

    /** Unterseite, auf der ein Eintrag steht (null = Hauptseite). */
    enum class Page(val title: String) { POWER("Genauigkeit & Akku"), AUTOMATION("Automatik & Sicherheit"), TEST("Entwickler → Testmodus") }

    companion object {
        /** Treffer in der Reihenfolge der Einstellungen, Treffer im Titel zuerst. Groß/klein und Umlaut-Punkte sind egal,
         *  bei mehreren Wörtern müssen alle vorkommen. Ohne [developer] bleiben die Entwickler-Einträge versteckt. */
        fun matching(query: String, developer: Boolean = true): List<SettingsItem> {
            val words = fold(query).split(Regex("\\s+")).filter { it.isNotEmpty() }
            if (words.isEmpty()) return emptyList()
            val hits = entries.filter { item ->
                (developer || !item.developer) && fold(item.title + " " + item.keywords).let { text -> words.all { text.contains(it) } }
            }
            val inTitle = hits.filter { item -> fold(item.title).let { t -> words.all { t.contains(it) } } }
            return inTitle + hits.filter { it !in inTitle }
        }

        private fun fold(s: String): String =
            Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "")
    }
}
