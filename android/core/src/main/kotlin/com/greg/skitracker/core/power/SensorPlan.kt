package com.greg.skitracker.core.power

import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.LocationConfiguration
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Was in welchem Zustand (Fahrt, Lift, Stillstand) misst und was mit den Daten passiert. Die Akku-Profile sind
 * Vorlagen für diesen Plan; „Benutzerdefiniert“ stellt jedes Feld einzeln ein. Gegenstück zu `SensorPlan.swift`.
 * Fehlende Felder bekommen beim Lesen den Wert der Vorlage „Ausgewogen“ (Standardwerte unten).
 */
@Serializable
data class SensorPlan(
    /** GPS während der Fahrt (und beim Gehen). */
    val runGPS: LocationConfiguration = LocationConfiguration.balanced,
    /** GPS im Lift, wenn [throttleInLift]. */
    val liftGPS: LocationConfiguration = LocationConfiguration.idle,
    /** GPS in der Auto-Pause. */
    val pauseGPS: LocationConfiguration = LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 100.0),
    val throttleInLift: Boolean = true,
    val autoPause: Boolean = true,
    val motion: MotionLevel = MotionLevel.BASIC,
    /** Bewegungssensoren auch im Lift und in Pausen (Sturz-Hinweis, Liftanalyse); sonst angehalten. */
    val motionInLift: Boolean = false,
    val fusion: FusionTiming = FusionTiming.OFF,
    /** So viele Tage bleiben die IMU-Rohdaten liegen; null = bis man sie selbst löscht. */
    val keepRawDays: Int? = 14,
) {
    /** Wie stark die Bewegungssensoren (Beschleunigung, Gyroskop) laufen. */
    @Serializable
    enum class MotionLevel(val sampleRate: Double) {
        /** keine Bewegungssensoren */
        @SerialName("off") OFF(0.0),
        /** 25 Hz, nur Kennzahlen je Sekunde */
        @SerialName("basic") BASIC(25.0),
        /** 50 Hz, Rohdaten gespeichert, Fusion und Schwunganalyse möglich */
        @SerialName("technique") TECHNIQUE(50.0),
        /** 100 Hz, Rohdaten, Fusion */
        @SerialName("maximum") MAXIMUM(100.0);

        /** Ob die Rohdaten (jede einzelne Messung) gespeichert werden; nötig für die Fusion. */
        val storesRaw: Boolean get() = this == TECHNIQUE || this == MAXIMUM
    }

    /** Wann die Fusion (GPS + Bewegungssensoren, geglättet) je Abfahrt rechnet. */
    @Serializable
    enum class FusionTiming {
        @SerialName("off") OFF,
        /** im Lift, sobald eine Abfahrt zu Ende ist */
        @SerialName("afterRun") AFTER_RUN,
        /** beim Beenden des Skitags */
        @SerialName("dayEnd") DAY_END,
        /** nur, während das Handy lädt und die App offen ist */
        @SerialName("whileCharging") WHILE_CHARGING,
        /** nur über „Neu berechnen“ in der Abfahrt */
        @SerialName("manual") MANUAL,
    }

    /** Die Fusion läuft nur mit gespeicherten Rohdaten. */
    val fusionEnabled: Boolean get() = motion.storesRaw && fusion != FusionTiming.OFF

    /** GPS-Einstellung für einen Zustand der [PowerPolicy]. */
    fun configuration(state: PowerPolicy.State): LocationConfiguration = when (state) {
        PowerPolicy.State.MOVING -> runGPS
        PowerPolicy.State.LIFT -> if (throttleInLift) liftGPS else runGPS
        PowerPolicy.State.STATIONARY -> pauseGPS
    }

    /** Ob die Bewegungssensoren in diesem Zustand laufen. `liftEnding`: im Lift, aber es steigt nicht mehr (Bergstation). */
    fun motionActive(state: PowerPolicy.State, liftEnding: Boolean = false): Boolean {
        if (motion == MotionLevel.OFF) return false
        return state == PowerPolicy.State.MOVING || motionInLift || (state == PowerPolicy.State.LIFT && liftEnding)
    }

    /** Geschätzte Rohdatenmenge pro Stunde Fahrt (MB). */
    val rawMegabytesPerHour: Double
        get() = if (motion.storesRaw) motion.sampleRate * 3600 * ImuFileCodec.BYTES_PER_SAMPLE / 1_000_000 else 0.0

    /** Stabiler Fingerabdruck (Akku-Messung je Plan bei „Benutzerdefiniert“), FNV-1a 64 bit. */
    val fingerprint: String
        get() {
            val data = json.encodeToString(serializer(), this).toByteArray()
            var hash = -0x340d631b7bdddcdbL // 0xcbf29ce484222325
            for (b in data) {
                hash = hash xor (b.toLong() and 0xFF)
                hash *= 0x100000001b3L
            }
            return java.lang.Long.toUnsignedString(hash, 16)
        }

    companion object {
        private val json = Json { encodeDefaults = true }

        fun template(profile: PowerProfile): SensorPlan = when (profile) {
            PowerProfile.BATTERY_SAVER -> SensorPlan(
                runGPS = LocationConfiguration.batterySaver,
                liftGPS = LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 80.0),
                pauseGPS = LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 200.0),
                motion = MotionLevel.OFF,
            )
            PowerProfile.BALANCED, PowerProfile.CUSTOM -> SensorPlan()
            PowerProfile.TECHNIQUE -> SensorPlan(
                runGPS = LocationConfiguration(LocationConfiguration.Accuracy.BEST, 0.0),
                motion = MotionLevel.TECHNIQUE, fusion = FusionTiming.AFTER_RUN,
            )
            PowerProfile.PRECISE -> SensorPlan(
                runGPS = LocationConfiguration.precise, liftGPS = LocationConfiguration.precise,
                pauseGPS = LocationConfiguration.idle, throttleInLift = false, motion = MotionLevel.MAXIMUM,
                motionInLift = true, fusion = FusionTiming.AFTER_RUN, keepRawDays = null,
            )
        }
    }
}
