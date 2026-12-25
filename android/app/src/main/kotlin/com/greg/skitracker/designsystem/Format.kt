package com.greg.skitracker.designsystem

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.FreeBreakfast
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.HourglassBottom
import androidx.compose.material.icons.filled.Tram
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.sensors.LocationConfiguration
import java.text.NumberFormat
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

/** Einheitliche Formatierung für die ganze App (metrisch, deutsch), wie `Formatters.swift`. */
object Format {
    private val de = Locale.GERMANY

    private fun number(v: Double, digits: Int): String = NumberFormat.getNumberInstance(de).apply {
        minimumFractionDigits = digits
        maximumFractionDigits = digits
    }.format(v)

    /** m/s → „54,3 km/h“ */
    fun speed(metersPerSecond: Double?): String = metersPerSecond?.let { number(it * 3.6, 1) + " km/h" } ?: "–"

    /** Meter → „850 m“ bzw. „12,4 km“ */
    fun distance(meters: Double): String =
        if (meters < 1000) number(meters, 0) + " m" else number(meters / 1000, 1) + " km"

    /** Höhe → „2.310 m“ */
    fun altitude(meters: Double?): String = meters?.let { number(it, 0) + " m" } ?: "–"

    /** Flugzeit → „Sprung 0,6 s“ */
    fun jump(airtime: Double): String = "Sprung " + number(airtime, 1) + " s"

    /** Dauer mit Einheit → „5:09 min“ bzw. „1:05:09 h“. Ohne sie läse sich „9:57“ neben einer Uhrzeit wie eine zweite Uhrzeit. */
    fun duration(seconds: Double): String = timer(seconds) + if (seconds.roundToInt() >= 3600) " h" else " min"

    /** Laufende Uhr ohne Einheit → „1:05:09“ bzw. „5:09“ */
    fun timer(seconds: Double): String {
        val s = seconds.roundToInt()
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, sec) else "%d:%02d".format(m, sec)
    }

    /** Längere Zeiträume → „3 h 40 min“, „3 h“ bzw. „40 min“ (auf Minuten gerundet) */
    fun hoursMinutes(seconds: Double): String {
        val total = (seconds / 60).roundToInt()
        val h = total / 60
        val m = total % 60
        return when {
            h == 0 -> "$m min"
            m == 0 -> "$h h"
            else -> "$h h $m min"
        }
    }

    /** Ganze Zahl mit Tausenderpunkt. */
    /** „1 Abfahrt“, „5 Abfahrten“ */
    fun runs(count: Int): String = if (count == 1) "1 Abfahrt" else "$count Abfahrten"

    /** „1 Fahrt auf 1 Piste“, „18 Fahrten auf 11 Pisten“; ohne erkannte Piste nur „1 Fahrt“. */
    fun rides(count: Int, pistes: Int): String {
        val rides = if (count == 1) "1 Fahrt" else "$count Fahrten"
        if (pistes <= 0) return rides
        return rides + " " + if (pistes == 1) "auf 1 Piste" else "auf $pistes Pisten"
    }

    fun integer(v: Double): String = number(v, 0)

    fun decimal(v: Double, digits: Int = 1): String = number(v, digits)

    /** Dateigröße wie iOS `.byteCount(style: .file)` (1000er-Schritte). */
    fun bytes(n: Long): String = when {
        n < 1_000 -> "$n Byte"
        n < 1_000_000 -> "${number(n / 1e3, 0)} KB"
        n < 1_000_000_000 -> "${number(n / 1e6, 1)} MB"
        else -> "${number(n / 1e9, 2)} GB"
    }

    private val zone: ZoneId get() = ZoneId.systemDefault()
    private val dayFormat = DateTimeFormatter.ofPattern("EEEE, d. MMMM yyyy", de)
    private val shortDayFormat = DateTimeFormatter.ofPattern("d. MMM yyyy", de)
    private val timeFormat = DateTimeFormatter.ofPattern("HH:mm", de)

    fun day(t: Time): String = dayFormat.format(Instant.ofEpochMilli((t * 1000).toLong()).atZone(zone))
    fun shortDay(t: Time): String = shortDayFormat.format(Instant.ofEpochMilli((t * 1000).toLong()).atZone(zone))
    fun time(t: Time): String = timeFormat.format(Instant.ofEpochMilli((t * 1000).toLong()).atZone(zone))
}

/** Anzeige von Abschnittsarten (wie `SegmentKind+Display.swift`): überall gleich verwenden. */
val SegmentKind.title: String
    get() = when (this) {
        SegmentKind.RUN -> "Abfahrt"
        SegmentKind.LIFT -> "Liftfahrt"
        SegmentKind.PAUSE -> "Pause"
        SegmentKind.QUEUE -> "Anstehen"
        SegmentKind.WALK -> "Gehen"
        SegmentKind.OTHER -> "Sonstiges"
    }

val SegmentKind.activityTitle: String
    get() = when (this) {
        SegmentKind.RUN -> "Auf der Piste"
        SegmentKind.LIFT -> "Im Lift"
        SegmentKind.PAUSE -> "Pause"
        SegmentKind.QUEUE -> "Am Lift anstehen"
        SegmentKind.WALK -> "Zu Fuß"
        SegmentKind.OTHER -> "Unterwegs"
    }

val SegmentKind.icon: ImageVector
    get() = when (this) {
        SegmentKind.RUN -> Icons.Filled.DownhillSkiing
        SegmentKind.LIFT -> Icons.Filled.Tram
        SegmentKind.PAUSE -> Icons.Filled.FreeBreakfast
        SegmentKind.QUEUE -> Icons.Filled.HourglassBottom
        SegmentKind.WALK -> Icons.Filled.DirectionsWalk
        SegmentKind.OTHER -> Icons.Filled.HelpOutline
    }

val SegmentKind.color: Color
    get() = when (this) {
        SegmentKind.RUN -> AppColors.run
        SegmentKind.LIFT -> AppColors.lift
        SegmentKind.PAUSE -> AppColors.pause
        SegmentKind.QUEUE -> AppColors.queue
        SegmentKind.WALK -> AppColors.walk
        SegmentKind.OTHER -> AppColors.quiet
    }

/** Pistenfarbe wie auf der Karte. */
val PisteDifficulty.color: Color
    get() = when (this) {
        PisteDifficulty.NOVICE, PisteDifficulty.EASY -> AppColors.pisteBlue
        PisteDifficulty.INTERMEDIATE -> AppColors.pisteRed
        PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT -> AppColors.pisteBlack
        PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> AppColors.pisteOrange
        PisteDifficulty.UNKNOWN -> Color(0xFF7D7D7D)
    }

/** Akku-Profile und GPS-Zustände (wie `PowerSettingsSections.swift`). */
val PowerProfile.title: String
    get() = when (this) {
        PowerProfile.BATTERY_SAVER -> "Akku-Sparer"
        PowerProfile.BALANCED -> "Ausgewogen"
        PowerProfile.TECHNIQUE -> "Technik"
        PowerProfile.PRECISE -> "Maximal"
        PowerProfile.CUSTOM -> "Benutzerdefiniert"
    }

/** Ein Satz für die Liste. */
val PowerProfile.summary: String
    get() = when (this) {
        PowerProfile.BATTERY_SAVER -> "GPS grob, keine Bewegungssensoren. Für lange, kalte Tage."
        PowerProfile.BALANCED -> "Genaues GPS, Kurven und Sprünge je Sekunde. Für normale Skitage."
        PowerProfile.TECHNIQUE -> "Jede GPS-Messung, Sensoren mit 50 Hz, Fusion und Schwunganalyse."
        PowerProfile.PRECISE -> "Alles auf Höchststufe: Navigations-GPS, 100 Hz, auch im Lift."
        PowerProfile.CUSTOM -> "Jeden Wert selbst einstellen."
    }

val PowerProfile.explanation: String
    get() = when (this) {
        PowerProfile.BATTERY_SAVER -> "Akku-Sparer: GPS auf etwa 10 m genau, im Lift und in Pausen stark gedrosselt, keine Bewegungssensoren."
        PowerProfile.BALANCED -> "Ausgewogen: beste Genauigkeit, im Lift und in Pausen gedrosselt; Gyroskop und Beschleunigung mit 25 Hz für Aufkantwinkel, Kurven und Sprünge."
        PowerProfile.TECHNIQUE -> "Technik: jede GPS-Messung, Bewegungssensoren mit 50 Hz als Rohdaten; nach jeder Abfahrt rechnet die Fusion die Bahn und die Schwünge (Radius, Kurvenlage, Dauer). Braucht mehr Akku."
        PowerProfile.PRECISE -> "Maximal: jede GPS-Messung im Navigationsmodus, Bewegungssensoren mit 100 Hz, auch im Lift (Sturz-Hinweis), Rohdaten bleiben, bis du sie löschst. Höchste Genauigkeit, braucht am meisten Akku."
        PowerProfile.CUSTOM -> "Benutzerdefiniert: jeden Teil des Plans selbst wählen."
    }

val SensorPlan.MotionLevel.title: String
    get() = when (this) {
        SensorPlan.MotionLevel.OFF -> "Aus"
        SensorPlan.MotionLevel.BASIC -> "Basis 25 Hz"
        SensorPlan.MotionLevel.TECHNIQUE -> "Technik 50 Hz"
        SensorPlan.MotionLevel.MAXIMUM -> "Maximal 100 Hz"
    }

val SensorPlan.FusionTiming.title: String
    get() = when (this) {
        SensorPlan.FusionTiming.OFF -> "Aus"
        SensorPlan.FusionTiming.AFTER_RUN -> "Nach jeder Abfahrt"
        SensorPlan.FusionTiming.DAY_END -> "Am Tagesende"
        SensorPlan.FusionTiming.WHILE_CHARGING -> "Nur beim Laden"
        SensorPlan.FusionTiming.MANUAL -> "Nur von Hand"
    }

val LocationConfiguration.title: String
    get() = if (distanceFilter == 0.0) "${accuracy.title}, jede Messung" else "${accuracy.title}, alle ${distanceFilter.toInt()} m"

val LocationConfiguration.Accuracy.title: String
    get() = when (this) {
        LocationConfiguration.Accuracy.NAVIGATION -> "Navigation"
        LocationConfiguration.Accuracy.BEST -> "Beste"
        LocationConfiguration.Accuracy.TEN_METERS -> "≈ 10 m"
        LocationConfiguration.Accuracy.HUNDRED_METERS -> "≈ 100 m"
    }

val PowerPolicy.State.title: String
    get() = when (this) {
        PowerPolicy.State.MOVING -> "GPS genau"
        PowerPolicy.State.LIFT -> "GPS gedrosselt (Lift)"
        PowerPolicy.State.STATIONARY -> "Auto-Pause"
    }
