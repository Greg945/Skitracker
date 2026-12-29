package com.greg.skitracker.core.band

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.Segment
import java.util.Locale
import kotlin.math.roundToInt

/** Was das Band am Handgelenk zeigen soll. Alle Werte in m, s und m/s. */
data class BandValues(
    val activity: Activity,
    val speed: Double = 0.0,
    val topSpeed: Double = 0.0,
    /** Strecke auf Ski, ohne Lifte. */
    val distance: Double = 0.0,
    val descent: Double = 0.0,
    val runs: Int = 0,
    /** Laufende Abfahrt, sonst die letzte. */
    val run: Segment? = null,
    val altitude: Double? = null,
    /** Piste, auf der man gerade ist, bzw. der Lift. */
    val place: String? = null,
    /** Im Lift: Anteil der Strecke (0–1) und Zeit bis zur Station. */
    val liftFraction: Double? = null,
    val liftRemaining: Double? = null,
    val navigation: Navigation? = null,
    /** Akku des Handys, 0–1 (null beim Laden). */
    val phoneBattery: Double? = null,
) {
    /** [icon]: Wetterbild, hinter dem das Zifferblatt den Status zeigt. */
    enum class Activity(val icon: Int, val title: String) { RUN(800, "Abfahrt"), LIFT(801, "Lift"), PAUSE(501, "Pause"), NO_GPS(741, "Kein GPS") }

    /** Nächster Schritt der Navi: „320 m Links auf 14“ und „Noch 2,1 km bis …“. */
    data class Navigation(val step: String, val rest: String)

    companion object {
        /** So lange in Fahrt ohne neuen Ort: kein GPS, s. In Lift und Pause misst das GPS absichtlich selten. */
        const val NO_GPS_AFTER = 20.0
    }
}

/**
 * Anzeigemodus des Huawei Bands: macht aus den Werten der Aufzeichnung die Nachrichten an „Gadgetbridge IMU“ und merkt sich,
 * welche Seite die Musik-Ansicht zeigt. Ohne Android, damit es sich testen lässt; senden und empfangen macht `BandDisplayService`.
 *
 * Belegung (Gregs Auftrag vom 29.12.2026): Vor und Zurück blättern, Play/Pause springt zur ersten Seite, Lauter und Leiser sind frei.
 */
class BandDisplay {
    enum class Page { NOW, RUN, DAY, PHONE, NAVIGATION }

    private var page = Page.NOW
    private var values: BandValues? = null
    private var weather: Map<String, Any>? = null
    private var weatherAt = Double.NEGATIVE_INFINITY

    /** Alles, was jetzt zu senden ist, je Eintrag ein Broadcast (Gadgetbridge IMU wertet nur eine Art je Broadcast aus). Einmal pro Sekunde. */
    @Synchronized
    fun tick(new: BandValues, now: Time): List<Map<String, Any>> {
        values = new
        if (page == Page.NAVIGATION && new.navigation == null) page = Page.NOW
        return listOfNotNull(speed(new), weather(new, now), music(new))
    }

    /** Eingabe vom Band. Liefert die neue Musik-Ansicht, damit das Blättern nicht auf die nächste Sekunde wartet, sonst null. */
    @Synchronized
    fun button(name: String?): Map<String, Any>? {
        val v = values ?: return null
        val pages = pages(v)
        val at = pages.indexOf(page).coerceAtLeast(0)
        page = when (name) {
            "next" -> pages[(at + 1) % pages.size]
            "previous" -> pages[(at + pages.size - 1) % pages.size]
            // Das Band meldet je nach Zustand das eine oder das andere
            "play", "pause" -> Page.NOW
            else -> return null
        }
        return music(v)
    }

    private fun pages(v: BandValues) = Page.entries.filter { it != Page.NAVIGATION || v.navigation != null }

    /** Tempo für das Zahlenrad, auch im Stand. */
    private fun speed(v: BandValues): Map<String, Any> = mapOf("percent" to liveSpeed(v).coerceIn(0, 99))

    /** Höchsttempo, Strecke und Status: bei Änderung, höchstens alle [WEATHER_MIN] s, sonst jede Minute (nach 2 min käme das echte Wetter zurück). */
    private fun weather(v: BandValues, now: Time): Map<String, Any>? {
        val km = (v.distance / 1000).toInt().coerceIn(0, 127)
        // `value` muss zwischen min und max liegen, sonst verschiebt das Band die Grenzen
        val new = mapOf<String, Any>("max" to kmh(v.topSpeed).coerceIn(0, 127), "min" to km, "value" to km, "mode" to 63, "icon" to v.activity.icon)
        if (now - weatherAt < if (new == weather) WEATHER_REPEAT else WEATHER_MIN) return null
        weather = new
        weatherAt = now
        return new
    }

    private fun music(v: BandValues): Map<String, Any> {
        val (title, subtitle) = text(v)
        return mapOf("title" to clean(title), "subtitle" to clean(subtitle), "state" to 3, "volume" to bar(v), "volumeMax" to 100)
    }

    /** Balken: im Lift der Weg zur Station, sonst das Tempo im Vergleich zum Höchsttempo des Tages. */
    private fun bar(v: BandValues): Int {
        val share = if (v.activity == BandValues.Activity.LIFT) v.liftFraction ?: 0.0
            else if (v.topSpeed > 0) liveSpeed(v) / (v.topSpeed * 3.6) else 0.0
        return (share * 100).roundToInt().coerceIn(0, 100)
    }

    private fun text(v: BandValues): Pair<String, String> = when (page) {
        Page.NOW -> when (v.activity) {
            BandValues.Activity.LIFT -> "Lift" + (v.liftRemaining?.let { ", noch ${minutes(it)}" } ?: "") to (v.place ?: "${runs(v.runs)} heute")
            BandValues.Activity.NO_GPS -> "Kein GPS" to "Max ${kmh(v.topSpeed)} km/h"
            else -> "${liveSpeed(v)} km/h" to listOfNotNull(v.place, "Max ${kmh(v.topSpeed)}").joinToString(" | ")
        }
        Page.RUN -> v.run?.let { r ->
            "Abfahrt ${v.runs}: max ${kmh(r.maxSpeed)} km/h" to "${meters(r.descent)} tief | ${distance(r.distance)} | ${clock(r.duration)} min"
        } ?: ("Letzte Abfahrt" to "Noch keine")
        Page.DAY -> "${runs(v.runs)} | ${distance(v.distance)}" to "${meters(v.descent)} tief | Max ${kmh(v.topSpeed)} km/h"
        Page.PHONE -> "Höhe ${v.altitude?.let { meters(it) } ?: "unbekannt"}" to "Handy-Akku ${v.phoneBattery?.let { "${(it * 100).roundToInt()} %" } ?: "lädt"}"
        Page.NAVIGATION -> v.navigation?.let { it.step to it.rest } ?: ("Navi" to "Aus")
    }

    companion object {
        const val WEATHER_MIN = 15.0
        const val WEATHER_REPEAT = 60.0
        /** So viele Zeichen zeigt eine Zeile der Musik-Ansicht. */
        const val MAX_TEXT = 60

        private fun liveSpeed(v: BandValues) = if (v.activity == BandValues.Activity.NO_GPS) 0 else kmh(v.speed)
        private fun kmh(metersPerSecond: Double) = (metersPerSecond * 3.6).roundToInt()
        private fun meters(m: Double) = String.format(Locale.GERMANY, "%,d m", m.roundToInt())
        private fun distance(m: Double) = if (m < 1000) meters(m) else String.format(Locale.GERMANY, "%.1f km", m / 1000)
        private fun runs(n: Int) = if (n == 1) "1 Abfahrt" else "$n Abfahrten"
        private fun clock(s: Double) = s.roundToInt().let { "%d:%02d".format(it / 60, it % 60) }
        private fun minutes(s: Double) = if (s < 60) "unter 1 min" else "${(s / 60).roundToInt()} min"

        /** Nur Zeichen, die das Band sicher zeigt: kein Zeilenumbruch, keine Emojis, keine typografischen Zeichen. */
        fun clean(text: String): String = buildString {
            for (c in text) when {
                c == '·' -> append('|')
                c == '–' || c == '—' -> append('-')
                c in "„“”" -> append('"')
                c in "‚‘’" -> append('\'')
                c.isWhitespace() || c == '\u00A0' || c == '\u202F' -> append(' ')
                c.code in 32..126 || c.isLetter() || c in "°€²" || c in '←'..'↙' || c in '▁'..'█' -> append(c)
            }
        }.trim().take(MAX_TEXT)
    }
}
