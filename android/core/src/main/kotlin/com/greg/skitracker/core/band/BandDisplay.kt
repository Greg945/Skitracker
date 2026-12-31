package com.greg.skitracker.core.band

import com.greg.skitracker.core.tracking.Segment
import java.util.Locale
import kotlin.math.roundToInt

/** Was das Band am Handgelenk zeigen soll. Alle Werte in m, s und m/s. */
data class BandValues(
    val activity: Activity,
    val speed: Double = 0.0,
    val topSpeed: Double = 0.0,
    /** Strecke auf Ski heute, ohne Lifte. */
    val distance: Double = 0.0,
    val descent: Double = 0.0,
    val runs: Int = 0,
    /** Laufende Abfahrt, sonst die letzte. */
    val run: Segment? = null,
    val altitude: Double? = null,
    /** Lufttemperatur, °C (null ohne gespeicherte Vorhersage). */
    val temperature: Double? = null,
    /** Piste oder Lift, sonst der Ort in Worten („Bei der Talstation …“). */
    val place: String? = null,
    /** Im Lift: Anteil der Strecke bis zur Station (0–1). */
    val liftFraction: Double? = null,
    val navigation: Navigation? = null,
    /** Akku des Handys, 0–1 (null beim Laden). */
    val phoneBattery: Double? = null,
    /** Snowboard-Kurs auf dem Band, null wenn er aus ist. */
    val course: CoursePage? = null,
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
 * Mit dem Snowboard-Kurs kommt vorne die Seite „Übung“ dazu, dort gilt für die übrigen Tasten [CourseRemote].
 */
class BandDisplay {
    enum class Page { COURSE, NOW, PHONE, RUN, DAY, NAVIGATION }

    private var page = Page.NOW
    private var values: BandValues? = null
    private val remote = CourseRemote()

    /** Alles, was jetzt zu senden ist, je Eintrag ein Broadcast (Gadgetbridge IMU wertet nur eine Art je Broadcast aus). Einmal pro Sekunde. */
    @Synchronized
    fun tick(new: BandValues): List<Map<String, Any>> {
        if (new.course != null && values?.course == null) page = Page.COURSE
        if (new.course == null && page == Page.COURSE) page = Page.NOW
        values = new
        if (page == Page.NAVIGATION && new.navigation == null) page = Page.NOW
        return listOf(face(new), wheel(new), music(new))
    }

    /** Zum Schluss: Status BEREIT (kein Skitag läuft) mit Tempo 0, Höchsttempo und Temperatur bleiben. Zweimal zu senden ([READY_COUNT]). */
    @Synchronized
    fun ready(): List<Map<String, Any>> {
        val v = (values ?: BandValues(BandValues.Activity.PAUSE)).copy(speed = 0.0)
        return listOf(face(v) + ("icon" to READY_ICON), wheel(v))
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
            "play", "pause" -> if (page == Page.COURSE) return null else pages.first()
            else -> return null
        }
        return music(v)
    }

    /** Taste, die auf der Seite „Übung“ den Kurs steuert, sonst null. */
    @Synchronized
    fun courseInput(event: String, value: String?): CourseInput? = if (page == Page.COURSE && values?.course != null) remote.input(event, value) else null

    /** Die Übung hat gewechselt: die neue Musik-Ansicht, wenn sie gerade zu sehen ist. */
    @Synchronized
    fun course(new: CoursePage?): Map<String, Any>? {
        if (page != Page.COURSE || new == null) return null
        return values?.copy(course = new)?.also { values = it }?.let(::music)
    }

    private fun pages(v: BandValues) = Page.entries.filter { (it != Page.NAVIGATION || v.navigation != null) && (it != Page.COURSE || v.course != null) }

    /** Tempo für das Zahlenrad, auch im Stand. */
    private fun wheel(v: BandValues): Map<String, Any> = mapOf("percent" to liveSpeed(v).coerceIn(0, 99))

    /**
     * Wetterfelder des Zifferblatts „ski-kombi“: Tempo als Zahl, Höchsttempo, Temperatur und Status. Immer das echte Tempo: Liegt es unter
     * der Temperatur, gleicht Gadgetbridge IMU das selbst aus. Ohne Vorhersage fehlt `min`, statt eine Temperatur zu erfinden.
     */
    private fun face(v: BandValues): Map<String, Any> {
        val speed = liveSpeed(v).coerceIn(0, 99)
        return buildMap {
            put("value", speed)
            put("max", kmh(v.topSpeed).coerceIn(speed, 127))   // nie kleiner als das Tempo
            v.temperature?.let { put("min", it.roundToInt().coerceIn(-60, 60)) }
            put("icon", v.activity.icon)
            put("mode", 63)
        }
    }

    private fun music(v: BandValues): Map<String, Any> {
        if (page == Page.COURSE && v.course != null) return remote.music(v.course)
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
        Page.COURSE -> v.course.let { (it?.title ?: "") to (it?.subtitle ?: "") }
        // Tempo und Höchsttempo stehen schon auf dem Zifferblatt
        Page.NOW -> (if (v.activity == BandValues.Activity.NO_GPS) null else v.place).let { it ?: v.activity.title } to "Strecke ${distance(v.distance)}"
        Page.PHONE -> "Handy-Akku ${v.phoneBattery?.let { "${(it * 100).roundToInt()} %" } ?: "lädt"}" to "Höhe ${v.altitude?.let { meters(it) } ?: "unbekannt"}"
        Page.RUN -> v.run?.let { r ->
            "Abfahrt ${v.runs}: max ${kmh(r.maxSpeed)} km/h" to "${meters(r.descent)} tief | ${distance(r.distance)} | ${clock(r.duration)} min"
        } ?: ("Letzte Abfahrt" to "Noch keine")
        Page.DAY -> "${runs(v.runs)} | ${distance(v.distance)}" to "${meters(v.descent)} tief | Max ${kmh(v.topSpeed)} km/h"
        Page.NAVIGATION -> v.navigation?.let { it.step to it.rest } ?: ("Navi" to "Aus")
    }

    companion object {
        /** Wetterbild für BEREIT, nur im Zifferblatt „ski-kombi“. */
        const val READY_ICON = 601
        /** Das Band wechselt das Statusbild erst mit dem nächsten Senden. */
        const val READY_COUNT = 2
        /** So viele Zeichen zeigt eine Zeile der Musik-Ansicht. */
        const val MAX_TEXT = 60

        private fun liveSpeed(v: BandValues) = if (v.activity == BandValues.Activity.NO_GPS) 0 else kmh(v.speed)
        private fun kmh(metersPerSecond: Double) = (metersPerSecond * 3.6).roundToInt()
        private fun meters(m: Double) = String.format(Locale.GERMANY, "%,d m", m.roundToInt())
        private fun distance(m: Double) = if (m < 1000) meters(m) else String.format(Locale.GERMANY, "%.1f km", m / 1000)
        private fun runs(n: Int) = if (n == 1) "1 Abfahrt" else "$n Abfahrten"
        private fun clock(s: Double) = s.roundToInt().let { "%d:%02d".format(it / 60, it % 60) }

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
