package com.greg.skitracker.core.sensors

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.sqrt
import kotlin.math.tan

/** Ein Messkanal im Sensor-Labor (z. B. die x-Achse des Beschleunigungssensors). */
data class LabChannel(
    val name: String,
    val unit: String,
    /** Nachkommastellen in der Anzeige. */
    val digits: Int = 2,
    /** Als Kurve zeichnen (Breite/Länge z. B. nur als Zahl). */
    val charted: Boolean = true,
)

/**
 * Alle Sensoren, die das Sensor-Labor (Einstellungen → Entwickler) einzeln zeigen kann (wie `LabSensor.swift`). Eine absolute
 * Höhe wie auf dem iPhone liefert Android nicht.
 */
enum class LabSensor(val id: String, val group: Group, val channels: List<LabChannel>) {
    ACCELERATION("acceleration", Group.MOTION, axes("m/s²") + LabChannel("|a|", "m/s²")),
    LINEAR_ACCELERATION("linearAcceleration", Group.MOTION, axes("m/s²") + LabChannel("|a|", "m/s²")),
    GRAVITY("gravity", Group.MOTION, axes("m/s²")),
    GYROSCOPE("gyroscope", Group.MOTION, axes("°/s", 1) + LabChannel("|ω|", "°/s", 1)),
    ATTITUDE("attitude", Group.MOTION, listOf(LabChannel("Nicken", "°", 1), LabChannel("Rollen", "°", 1), LabChannel("Gieren", "°", 1))),
    PRESSURE("pressure", Group.ENVIRONMENT, listOf(LabChannel("Luftdruck", "hPa", 2), LabChannel("Höhe relativ", "m", 2))),
    MAGNETOMETER("magnetometer", Group.ENVIRONMENT, axes("µT", 1) + LabChannel("|B|", "µT", 1)),
    HEADING("heading", Group.ENVIRONMENT, listOf(LabChannel("Magnetisch", "°", 0), LabChannel("Geografisch", "°", 0), LabChannel("Genauigkeit", "°", 0))),
    GPS(
        "gps", Group.LOCATION,
        listOf(
            LabChannel("Tempo", "km/h", 1), LabChannel("Höhe", "m", 1), LabChannel("± Horizontal", "m", 1), LabChannel("± Vertikal", "m", 1),
            LabChannel("± Tempo", "km/h", 1), LabChannel("Kurs", "°", 0),
            LabChannel("Breite", "°", 6, charted = false), LabChannel("Länge", "°", 6, charted = false),
        ),
    ),
    ALTITUDE_COMPARISON("altitudeComparison", Group.LOCATION, listOf(LabChannel("GPS", "m", 1), LabChannel("Barometer", "m", 1)));

    enum class Group(val title: String) { MOTION("Bewegung"), ENVIRONMENT("Umgebung"), LOCATION("Ort und Höhe") }

    /** Alle Kanäle in einem Diagramm (gleiche Größe, z. B. Höhen) statt einem je Kanal. */
    val combinedChart: Boolean get() = this == ALTITUDE_COMPARISON

    /** Ob die Abtastrate wählbar ist (Bewegungssensoren). */
    val supportsRate: Boolean get() = group == Group.MOTION || this == MAGNETOMETER

    companion object {
        val rates = listOf(10, 50, 100)
    }
}

private fun axes(unit: String, digits: Int = 2) = listOf("x", "y", "z").map { LabChannel(it, unit, digits) }

/** Neigungsmesser für das Experiment „Hangneigung“: Handy flach auf den Hang legen. */
object Inclinometer {
    /** Neigung der Bildschirmebene gegen die Waagerechte, in Grad (0 = flach, 90 = senkrecht). */
    fun slopeDegrees(x: Double, y: Double, z: Double): Double? {
        val g = sqrt(x * x + y * y + z * z)
        if (g <= 0.1) return null
        return acos(minOf(1.0, abs(z) / g)) * 180 / PI
    }

    /** Gefälle in Prozent (100 % = 45°). */
    fun percent(degrees: Double): Double = if (degrees < 89.9) tan(degrees * PI / 180) * 100 else Double.POSITIVE_INFINITY

    /** Grobe Einordnung wie bei Pisten in Österreich: blau bis 25 %, rot bis 40 %, darüber schwarz. */
    enum class Rating { BLUE, RED, BLACK }

    fun rating(percent: Double): Rating = if (percent <= 25) Rating.BLUE else if (percent <= 40) Rating.RED else Rating.BLACK
}
