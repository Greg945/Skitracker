package com.greg.skitracker.core.safety

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.MotionReading

/**
 * Sturz-Hinweis: abruptes Anhalten aus schneller Fahrt, danach Liegenbleiben, nicht an einer Talstation.
 * Mit Bewegungssensoren muss zusätzlich ein Stoß messbar sein. Gegenstück zu `Core/Safety/FallDetector.swift`.
 */
class FallDetector(val tuning: Tuning = Tuning(), val liftBases: List<GeoPoint> = emptyList()) {
    constructor(resort: Resort?, tuning: Tuning = Tuning()) :
        this(tuning, resort?.lifts?.mapNotNull { it.line.firstOrNull() } ?: emptyList())

    data class Tuning(
        val fastSpeed: Double = 8.3,
        val stopWithin: Double = 3.0,
        val stillSpeed: Double = 1.0,
        val stillFor: Double = 45.0,
        val stillRadius: Double = 15.0,
        val liftBaseRadius: Double = 120.0,
        val cooldown: Double = 600.0,
        val minImpact: Double = 1.5,
        val impactWindow: Double = 5.0,
        /** Wer danach so weit weg (m) und so lange (s) so schnell (m/s) fährt, dem geht es gut: Hinweis zurücknehmen. */
        val recoveredDistance: Double = 100.0,
        val recoveredSpeed: Double = 4.0,
        val recoveredFor: Double = 5.0,
        /** Erst so viele Messungen in Folge mit Bewegung gelten als Weiterfahren. Im Liegen schirmt der Körper das GPS ab (iOS 4.21). */
        val movingFixes: Int = 3,
    )

    @kotlinx.serialization.Serializable
    data class Alert(val time: Time, val coordinate: GeoPoint, val speedBefore: Double) {
        /** Wo die Person jetzt ist (iOS 4.42): der letzte Ort, wenn er genau und neuer ist (sie kann ein Stück gegangen sein), sonst die Sturzstelle. */
        fun place(latest: LocationReading?): GeoPoint =
            if (latest != null && latest.timestamp > time && latest.horizontalAccuracy in 0.0..PRECISE_ENOUGH) latest.coordinate else coordinate

        companion object {
            /** Gröbere Orte (m) helfen beim Suchen weniger als die Sturzstelle. */
            const val PRECISE_ENOUGH = 30.0
        }
    }

    /** Offener Hinweis eines laufenden Tages, damit er einen Neustart der App übersteht (iOS 4.49). */
    @kotlinx.serialization.Serializable
    data class OpenAlert(val dayID: String, val alert: Alert, /** Seit wann er ohne Antwort offen ist. */ val raised: Time)

    private data class Candidate(val time: Time, val at: GeoPoint, val speed: Double)

    private val recent = mutableListOf<Pair<Time, Double>>()
    private var candidate: Candidate? = null
    /** Messungen mit Bewegung in Folge seit dem Halt. */
    private var moved = 0
    private var lastAlert: Time? = null
    private val impacts = mutableListOf<Pair<Time, Double>>()
    /** Seit wann nach einem Hinweis wieder gefahren wird. */
    private var ridingSince: Time? = null

    /** Fährt nach dem Hinweis [alert] wieder jemand weiter? Dann war es kein Sturz, oder er ist glimpflich ausgegangen. */
    fun hasRecovered(alert: Alert, r: LocationReading): Boolean {
        val v = r.speed
        if (r.horizontalAccuracy > 30 || v == null || v < tuning.recoveredSpeed ||
            GeoMath.distance(alert.coordinate, r.coordinate) < tuning.recoveredDistance
        ) {
            ridingSince = null
            return false
        }
        val since = ridingSince ?: r.timestamp
        ridingSince = since
        if (r.timestamp - since < tuning.recoveredFor) return false
        ridingSince = null
        return true
    }

    /** Merkt sich die Stöße der Bewegungssensoren. */
    fun noteMotion(m: MotionReading) {
        impacts.add(m.timestamp to m.peakAcceleration)
        impacts.removeAll { m.timestamp - it.first > tuning.stillFor + tuning.impactWindow * 4 }
    }

    private fun impactConfirms(time: Time): Boolean {
        val from = time - tuning.stopWithin - tuning.impactWindow
        val to = time + tuning.impactWindow
        val window = impacts.filter { it.first in from..to }
        if (window.isEmpty()) return true
        return window.any { it.second >= tuning.minImpact }
    }

    /** Verarbeitet eine GPS-Messung; gibt einen Hinweis zurück, wenn ein Sturz wahrscheinlich ist. */
    fun process(r: LocationReading): Alert? {
        val v = r.speed
        if (r.horizontalAccuracy > 30 || v == null || v < 0) return null
        val t = r.timestamp
        recent.add(t to v)
        recent.removeAll { t - it.first > tuning.stopWithin + 1 }

        candidate?.let { c ->
            if (GeoMath.distance(c.at, r.coordinate) > tuning.stillRadius || v > tuning.stillSpeed * 2) {
                moved += 1
                if (moved >= tuning.movingFixes) candidate = null   // wieder unterwegs: kein Sturz
                return null
            }
            moved = 0
            if (t - c.time >= tuning.stillFor) {
                candidate = null
                if (!impactConfirms(c.time)) return null
                lastAlert = t
                return Alert(c.time, c.at, c.speed)
            }
            return null
        }
        lastAlert?.let { if (t - it < tuning.cooldown) return null }
        if (v > tuning.stillSpeed) return null
        val fast = recent.filter { t - it.first <= tuning.stopWithin }.maxOfOrNull { it.second } ?: return null
        if (fast < tuning.fastSpeed) return null
        if (liftBases.any { GeoMath.distance(it, r.coordinate) < tuning.liftBaseRadius }) return null
        candidate = Candidate(t, r.coordinate, fast)
        moved = 0
        return null
    }
}


