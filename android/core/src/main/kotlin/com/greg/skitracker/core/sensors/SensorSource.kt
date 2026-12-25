package com.greg.skitracker.core.sensors

import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.merge
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Eine Quelle für Sensordaten, live (Handy) oder als Replay. Die Tracking-Logik sieht nur diesen Strom.
 * Gegenstück zu `Core/Sensors/SensorSource.swift`.
 */
interface SensorSource {
    /** Kurzer Name für Diagnose-Anzeigen. */
    val name: String
    /** Ob die Quelle auf diesem Gerät überhaupt Daten liefern kann. */
    val isAvailable: Boolean
    /** Kalter Strom: startet beim Sammeln, endet wenn die Quelle fertig ist oder das Sammeln abbricht. */
    fun events(): Flow<SensorEvent>
}

/** Eine Quelle, deren GPS-Genauigkeit und -Rate die `PowerPolicy` während der Aufzeichnung ändert. */
interface LocationConfigurable {
    var configuration: LocationConfiguration
}

/** Eine Quelle, die anhalten kann, wenn ihre Daten gerade nicht gebraucht werden. */
interface MotionPausable {
    var isPaused: Boolean
}

/** Eine Quelle der Bewegungssensoren, deren Rate und Rohdaten-Ausgabe der [com.greg.skitracker.core.power.SensorPlan] bestimmt. */
interface MotionConfigurable : MotionPausable {
    var motionLevel: com.greg.skitracker.core.power.SensorPlan.MotionLevel
}

/** Wie genau und wie oft GPS messen soll. */
@Serializable
data class LocationConfiguration(
    val accuracy: Accuracy,
    /** Mindestbewegung in Metern bis zum nächsten Punkt (0 = jede Messung). */
    val distanceFilter: Double,
) {
    @Serializable
    enum class Accuracy {
        /** Beste Genauigkeit plus Bewegungssensoren. */
        @SerialName("navigation") NAVIGATION,
        @SerialName("best") BEST,
        @SerialName("tenMeters") TEN_METERS,
        @SerialName("hundredMeters") HUNDRED_METERS,
    }

    companion object {
        /** In Fahrt kein Mindestabstand: Er spart am GPS-Empfänger nichts, aber wer steht (oder nach einem Sturz liegt),
         *  liefert dann keine Punkte mehr. Tacho, Pausen und Sturz-Hinweis brauchen sie (wie iOS 4.7). */
        val balanced = LocationConfiguration(Accuracy.BEST, 0.0)
        val precise = LocationConfiguration(Accuracy.NAVIGATION, 0.0)
        val batterySaver = LocationConfiguration(Accuracy.TEN_METERS, 0.0)
        val idle = LocationConfiguration(Accuracy.HUNDRED_METERS, 50.0)
    }
}

/** Führt mehrere Sensorquellen zu einem Ereignisstrom zusammen. */
class SensorHub(val sources: List<SensorSource>) {
    /** Alle verfügbaren Quellen gemeinsam. Endet, wenn alle Quellen fertig sind. */
    fun events(): Flow<SensorEvent> =
        merge(*sources.filter { it.isAvailable }.map { it.events() }.toTypedArray())
            .buffer(20_000, BufferOverflow.DROP_OLDEST)
}
