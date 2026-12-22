package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Ein GPS-Messpunkt, unabhängig von `android.location`. */
@Serializable
data class LocationReading(
    val timestamp: Time,
    val coordinate: GeoPoint,
    /** Höhe über Meer laut GPS (m), null wenn unbekannt. */
    val altitude: Double? = null,
    val horizontalAccuracy: Double,
    val verticalAccuracy: Double? = null,
    /** Geschwindigkeit in m/s (Doppler), null wenn ungültig. */
    val speed: Double? = null,
    val speedAccuracy: Double? = null,
    /** Kurs in Grad, null wenn ungültig. */
    val course: Double? = null,
    val courseAccuracy: Double? = null,
)

/** Barometer-Messung. [relativeAltitude] ist relativ zum Start der Messung. */
@Serializable
data class AltitudeReading(
    val timestamp: Time,
    val relativeAltitude: Double,
    /** kPa */
    val pressure: Double? = null,
)

/** Absolute Höhe über Meer (auf iOS `CMAltimeter`; auf Android nicht vorhanden). */
@Serializable
data class AbsoluteAltitudeReading(
    val timestamp: Time,
    val altitude: Double,
    /** Geschätzte Genauigkeit (1 σ, m). */
    val accuracy: Double,
    val precision: Double,
)

/** Zusammenfassung der Bewegungssensoren über etwa eine Sekunde. */
@Serializable
data class MotionReading(
    val timestamp: Time,
    /** Stärkster Stoß (Beschleunigung ohne Schwerkraft), g. */
    val peakAcceleration: Double,
    /** Effektivwert der Beschleunigung ohne Schwerkraft, g. */
    val vibration: Double,
    /** Effektivwert der Drehrate, rad/s. */
    val rotation: Double,
    val sampleCount: Int,
    /** Stärkste Drehrate um die Senkrechte, rad/s; positiv = Linkskurve. */
    val yawRate: Double? = null,
    val turnSwitches: Int? = null,
    val maxG: Double? = null,
    val minG: Double? = null,
    /** Flugzeit (s) eines in diesem Zeitraum beendeten Sprungs, 0 = keiner. */
    val airtime: Double? = null,
    /** Mittlere Drehrate um die Senkrechte, rad/s (null bei älteren Aufzeichnungen). */
    val meanYawRate: Double? = null,
    /** Drehwinkel um die Senkrechte in diesem Zeitraum, rad. */
    val yawAngle: Double? = null,
    /** Wie lange (s) vor `timestamp` die stärkste Drehrate (`yawRate`) lag. */
    val peakAge: Double? = null,
) {
    constructor(timestamp: Time, f: MotionFeatures) : this(
        timestamp, f.peakAcceleration, f.vibration, f.rotation, f.sampleCount,
        f.yawRate, f.turnSwitches, f.maxG, f.minG, f.airtime, f.meanYawRate, f.yawAngle, f.peakAge,
    )

    /** Zeitpunkt der stärksten Drehrate (Ende des Zeitraums, wenn unbekannt). */
    val peakYawTime: Time get() = timestamp - (peakAge ?: 0.0)
}

/** Ergebnis der Aktivitätserkennung. */
@Serializable
data class ActivityReading(
    /** Wann die Meldung kam. */
    val timestamp: Time,
    val kind: Kind,
    val confidence: Confidence,
    /** Seit wann diese Aktivität gilt. */
    val since: Time? = null,
) {
    @Serializable
    enum class Kind(val raw: String) {
        @SerialName("stationary") STATIONARY("stationary"),
        @SerialName("walking") WALKING("walking"),
        @SerialName("running") RUNNING("running"),
        @SerialName("automotive") AUTOMOTIVE("automotive"),
        @SerialName("cycling") CYCLING("cycling"),
        @SerialName("unknown") UNKNOWN("unknown");

        companion object {
            fun fromRaw(v: String?) = entries.firstOrNull { it.raw == v }
        }
    }

    @Serializable
    enum class Confidence(val raw: String) {
        @SerialName("low") LOW("low"),
        @SerialName("medium") MEDIUM("medium"),
        @SerialName("high") HIGH("high");

        companion object {
            fun fromRaw(v: String?) = entries.firstOrNull { it.raw == v }
        }
    }
}

/** Alles, was Sensoren liefern, in einem Strom. Neue Sensoren = neuer Fall. */
sealed interface SensorEvent {
    val timestamp: Time

    data class Location(val reading: LocationReading) : SensorEvent {
        override val timestamp get() = reading.timestamp
    }

    data class Altitude(val reading: AltitudeReading) : SensorEvent {
        override val timestamp get() = reading.timestamp
    }

    data class Activity(val reading: ActivityReading) : SensorEvent {
        override val timestamp get() = reading.timestamp
    }

    data class AbsoluteAltitude(val reading: AbsoluteAltitudeReading) : SensorEvent {
        override val timestamp get() = reading.timestamp
    }

    data class Motion(val reading: MotionReading) : SensorEvent {
        override val timestamp get() = reading.timestamp
    }

    /** IMU-Rohdaten (etwa 1 Paket pro Sekunde), nur wenn der Plan sie speichert (Fusion). */
    data class Imu(val batch: ImuBatch) : SensorEvent {
        override val timestamp get() = batch.timestamp
    }
}
