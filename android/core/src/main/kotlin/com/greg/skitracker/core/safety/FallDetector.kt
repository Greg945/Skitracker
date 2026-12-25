package com.greg.skitracker.core.safety

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.MotionReading
import kotlin.math.abs
import kotlin.math.max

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
        /** Orte bis zu dieser Genauigkeit (m) gelten als genau. Gröbere zählen bis zum zweiten Wert, wenn ihr Tempo verlässlich ist (m/s): Wer
         *  auf dem Handy liegt, schirmt das GPS ab. */
        val fineAccuracy: Double = 30.0,
        val coarseAccuracy: Double = 60.0,
        val maxSpeedAccuracy: Double = 2.0,
        /** Kommt so lange (s) gar kein Ort, läuft die Zeit mit dem Barometer weiter. Ändert sich die Höhe um mehr (m), wird gefahren. */
        val fixTimeout: Double = 10.0,
        val maxAltitudeChange: Double = 8.0,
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
    private var lastFix: Time? = null
    /** Barometer-Höhe beim ersten Wert nach dem Halt. */
    private var altitudeAtStop: Double? = null
    private var lastAlert: Time? = null
    private val impacts = mutableListOf<Pair<Time, Double>>()
    /** Seit wann nach einem Hinweis wieder gefahren wird. */
    private var ridingSince: Time? = null

    /** Fährt nach dem Hinweis [alert] wieder jemand weiter? Dann war es kein Sturz, oder er ist glimpflich ausgegangen. */
    fun hasRecovered(alert: Alert, r: LocationReading): Boolean {
        val v = r.speed
        if (!isUsable(r) || v == null || v < tuning.recoveredSpeed ||
            GeoMath.distance(alert.coordinate, r.coordinate) - max(0.0, r.horizontalAccuracy - tuning.fineAccuracy) < tuning.recoveredDistance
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

    /** Genau genug für Tempo und Ort, auch bei schlechtem Empfang. */
    fun isUsable(r: LocationReading): Boolean = r.horizontalAccuracy >= 0 && (r.horizontalAccuracy <= tuning.fineAccuracy ||
        r.horizontalAccuracy <= tuning.coarseAccuracy && (r.speedAccuracy ?: Double.POSITIVE_INFINITY) <= tuning.maxSpeedAccuracy)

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
        val t = r.timestamp
        candidate?.let { c ->
            // Unbrauchbare Orte sagen nichts, auch nicht, dass sich jemand bewegt
            if (r.horizontalAccuracy < 0 || r.horizontalAccuracy > tuning.coarseAccuracy) return null
            lastFix = t
            val isFine = r.horizontalAccuracy <= tuning.fineAccuracy
            val radius = tuning.stillRadius + if (isFine) 0.0 else r.horizontalAccuracy
            if (GeoMath.distance(c.at, r.coordinate) > radius || (isFine && (r.speed ?: 0.0) > tuning.stillSpeed * 2)) {
                moved += 1
                if (moved >= tuning.movingFixes) drop()   // wieder unterwegs: kein Sturz
                return null
            }
            moved = 0
            return finish(c, t)
        }
        val v = r.speed
        if (!isUsable(r) || v == null || v < 0) return null
        recent.add(t to v)
        recent.removeAll { t - it.first > tuning.stopWithin + 1 }
        lastAlert?.let { if (t - it < tuning.cooldown) return null }
        if (v > tuning.stillSpeed) return null
        val fast = recent.filter { t - it.first <= tuning.stopWithin }.maxOfOrNull { it.second } ?: return null
        if (fast < tuning.fastSpeed + if (r.horizontalAccuracy <= tuning.fineAccuracy) 0.0 else 2 * (r.speedAccuracy ?: 0.0)) return null
        val nearLift = tuning.liftBaseRadius + max(0.0, r.horizontalAccuracy - tuning.fineAccuracy)
        if (liftBases.any { GeoMath.distance(it, r.coordinate) < nearLift }) return null
        drop()
        candidate = Candidate(t, r.coordinate, fast)
        lastFix = t
        return null
    }

    /** Das Barometer läuft auch ohne GPS weiter: Liegt jemand auf dem Handy, kommt oft gar kein Ort mehr. */
    fun process(r: AltitudeReading): Alert? {
        val c = candidate ?: return null
        val start = altitudeAtStop ?: r.relativeAltitude
        altitudeAtStop = start
        if (abs(r.relativeAltitude - start) > tuning.maxAltitudeChange) { drop(); return null }
        // Kommen Orte, entscheiden sie. War der letzte schon in Bewegung, eher nicht liegen geblieben.
        if (moved != 0 || r.timestamp - (lastFix ?: c.time) < tuning.fixTimeout) return null
        return finish(c, r.timestamp)
    }

    private fun finish(c: Candidate, t: Time): Alert? {
        if (t - c.time < tuning.stillFor) return null
        drop()
        if (!impactConfirms(c.time)) return null
        lastAlert = t
        return Alert(c.time, c.at, c.speed)
    }

    private fun drop() {
        candidate = null
        altitudeAtStop = null
        moved = 0
    }
}
