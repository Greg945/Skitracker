package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.sensors.MotionTuning
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Alle Schwellwerte für Filter und Fusion an einer Stelle (Werte aus iOS `TrackingTuning`).
 * Wird mit dem Engine-Zustand gespeichert; fehlende Felder bekommen beim Lesen den Standardwert.
 */
@Serializable
data class TrackingTuning(
    /** GPS-Punkte mit schlechterer Genauigkeit (m) werden verworfen. */
    val maxHorizontalAccuracy: Double = 25.0,
    /** Schneller als das (m/s) zwischen zwei Punkten = Sprung/Ausreißer. */
    val maxPlausibleSpeed: Double = 45.0,
    /** Unter dieser Geschwindigkeit (m/s) gilt man als stehend. */
    val stationarySpeed: Double = 1.0,
    /** Doppler-Geschwindigkeit nur nutzen, wenn ihre Genauigkeit besser ist (m/s). */
    val maxSpeedAccuracy: Double = 2.0,
    /** Höchstgeschwindigkeit zählt erst nach so vielen Punkten in Folge. */
    val maxSpeedConsecutiveSamples: Int = 3,
    /** Glättung der angezeigten Geschwindigkeit (0…1). */
    val speedSmoothing: Double = 0.5,
    /** Höhenmeter erst zählen, wenn sich die Höhe so weit (m) in eine Richtung bewegt hat. */
    val altitudeHysteresis: Double = 2.0,
    /**
     * Wie [altitudeHysteresis], aber für Geräte ohne Barometer (Höhe nur aus GPS). GPS-Höhe rauscht um
     * mehrere Meter; mit 2 m würden die Tages-Höhenmeter um bis zu 16 % zu hoch (Replays ohne Barometer).
     */
    val gpsOnlyAltitudeHysteresis: Double = 8.0,
    /** Wie stark GPS-Höhe die Barometer-Drift pro Messung korrigiert (0…1). */
    val altitudeGPSCorrectionGain: Double = 0.02,
    /** GPS-Höhe nur zur Korrektur nutzen, wenn ihre Genauigkeit besser ist (m). */
    val maxVerticalAccuracy: Double = 15.0,
    /** Lücke (s), ab der zwei Punkte nicht mehr verbunden werden. */
    val maxGapForDistance: Double = 120.0,
    /** Absolute Höhe nur nutzen, wenn ihre Genauigkeit besser ist (m). */
    val maxAbsoluteAltitudeAccuracy: Double = 20.0,
    /** Wie stark die absolute Höhe die Barometer-Drift pro Messung korrigiert (0…1). */
    val absoluteAltitudeCorrectionGain: Double = 0.05,
    /** So lange (s) nach der letzten absoluten Höhe korrigiert die GPS-Höhe nicht. */
    val absoluteAltitudeHold: Double = 30.0,
    /** Punkte, die beim Eintreffen älter sind als das (s), werden bis zum ersten frischen Punkt verworfen. */
    val maxLocationAgeAtStart: Double = 10.0,
    /** Technik-Erkennung aus den Bewegungssensoren. */
    val motion: MotionTuning = MotionTuning(),
) {
    companion object {
        val standard = TrackingTuning()
    }
}

/** Wofür ein Tag aufgezeichnet wird. Bestimmt alle Schwellwerte und wird am Tag gespeichert. */
@Serializable
enum class TrackingMode(val raw: String) {
    /** Normaler Skitag. */
    @SerialName("ski") SKI("ski"),

    /** Testmodus zu Fuß: bergab/flach = „Abfahrt“, bergauf = „Liftfahrt“. Zählt nicht in die Statistik. */
    @SerialName("walkingTest") WALKING_TEST("walkingTest");

    val trackingTuning: TrackingTuning
        get() = when (this) {
            SKI -> TrackingTuning()
            WALKING_TEST -> TrackingTuning(
                stationarySpeed = 0.3,
                maxHorizontalAccuracy = 35.0,
                motion = MotionTuning(minLeanSpeed = 1.0),
            )
        }

    val segmentTuning: SegmentTuning
        get() = when (this) {
            SKI -> SegmentTuning()
            WALKING_TEST -> SegmentTuning(
                verticalWindow = 15.0,
                stationarySpeed = 0.35,
                liftClimbRate = 0.06,
                runSinkRate = 0.05,
                flatRunSpeed = 0.7,
                minSegmentDuration = 10.0,
                maxRunInterruption = 45.0,
                minLiftAscent = 4.0,
                minLiftDuration = 20.0,
                minRunDescent = 0.0,
                minRunMaxSpeed = 0.7,
                maxQueueDuration = 10 * 60.0,
                altitudeHysteresis = 1.0,
            )
        }

    val powerTuning: PowerPolicy.Tuning
        get() = when (this) {
            SKI -> PowerPolicy.Tuning()
            WALKING_TEST -> PowerPolicy.Tuning(
                stationarySpeed = 0.3,
                wakeSpeed = 0.6,
                wakeAltitudeChange = 2.0,
                liftClimbRate = 0.1,
                liftExitClimbRate = 0.03,
            )
        }

    /** Ab diesem Tempo gilt man für den Auto-Stopp als „in Bewegung“, m/s. */
    val movementSpeed: Double get() = if (this == SKI) 1.5 else 0.5

    /** Sturz-Hinweis und „Skigebiet verlassen“ ergeben nur beim Skifahren Sinn. */
    val usesSkiSafetyRules: Boolean get() = this == SKI

    companion object {
        fun fromRaw(v: String?) = entries.firstOrNull { it.raw == v }
    }
}
