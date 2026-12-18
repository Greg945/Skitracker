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

    /** Sekunden → „1:05:09“ bzw. „5:09“ */
    fun duration(seconds: Double): String {
        val s = seconds.roundToInt()
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, sec) else "%d:%02d".format(m, sec)
    }

    /** Ganze Zahl mit Tausenderpunkt. */
    fun integer(v: Double): String = number(v, 0)

    fun decimal(v: Double, digits: Int = 1): String = number(v, digits)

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
        SegmentKind.OTHER -> AppColors.textTertiary
    }

/** Pistenfarbe wie auf der Karte. */
val PisteDifficulty.color: Color
    get() = when (this) {
        PisteDifficulty.NOVICE, PisteDifficulty.EASY -> Color(0xFF2A6FDB)
        PisteDifficulty.INTERMEDIATE -> Color(0xFFD92A2A)
        PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT -> Color(0xFF1B1B1B)
        PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> Color(0xFFE8890C)
        PisteDifficulty.UNKNOWN -> Color(0xFF7D7D7D)
    }

/** Akku-Profile und GPS-Zustände (wie `PowerSettingsSections.swift`). */
val PowerProfile.title: String
    get() = when (this) {
        PowerProfile.BATTERY_SAVER -> "Akku-Sparer"
        PowerProfile.BALANCED -> "Ausgewogen"
        PowerProfile.PRECISE -> "Präzise"
        PowerProfile.CUSTOM -> "Benutzerdefiniert"
    }

val PowerProfile.explanation: String
    get() = when (this) {
        PowerProfile.BATTERY_SAVER -> "Akku-Sparer: GPS auf etwa 10 m genau, ein Punkt alle 12 m, im Lift und in Pausen stark gedrosselt. Für lange, kalte Tage."
        PowerProfile.BALANCED -> "Ausgewogen: beste Genauigkeit, ein Punkt alle 5 m, im Lift und in Pausen gedrosselt. Für normale Skitage."
        PowerProfile.PRECISE -> "Präzise: jede GPS-Messung mit höchster Genauigkeit, dazu Beschleunigung und Gyroskop für den Sturz-Hinweis, auch im Lift genauer. Für detaillierte Heatmaps, braucht am meisten Akku."
        PowerProfile.CUSTOM -> "Benutzerdefiniert: Genauigkeit und Abstand während der Fahrt selbst wählen."
    }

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
