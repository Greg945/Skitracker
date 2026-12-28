package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import kotlinx.serialization.Serializable
import kotlin.math.max

/**
 * Vergleicht das Doppler-Tempo mit dem Weg zwischen den Orten der letzten Sekunden. [SpeedGate] erkennt nur Sprünge: Bleibt ein
 * falsches Tempo ein paar Sekunden stehen oder steigt es langsam an, würde es zum Rekord. Verworfen wird nur, was sicher nicht
 * passt; ohne genügend Orte (Lücke, gedrosseltes oder stehendes GPS) zählt das Tempo.
 */
@Serializable
class DopplerCheck {
    @Serializable data class Sample(val time: Time, val coordinate: GeoPoint, val accuracy: Double, val speed: Double)

    private val recent = mutableListOf<Sample>()
    var rejectedCount = 0
        private set

    fun reset() = recent.clear()

    fun accepts(s: Sample, tuning: TrackingTuning): Boolean {
        val last = recent.lastOrNull()
        if (last != null && (s.time <= last.time || s.time - last.time > tuning.dopplerCheckMaxStep)) recent.clear()
        recent.add(s)
        recent.removeAll { s.time - it.time > tuning.dopplerCheckWindow }
        val ok = s.speed <= tuning.maxPlausibleSpeed && matchesPositions(s, tuning)
        if (!ok) rejectedCount += 1
        return ok
    }

    private fun matchesPositions(s: Sample, tuning: TrackingTuning): Boolean {
        val duration = s.time - recent.first().time
        if (duration <= 0) return true
        var way = 0.0
        var driven = 0.0
        for ((a, b) in recent.zipWithNext()) {
            val step = GeoMath.distance(a.coordinate, b.coordinate)
            if (step < 0.01) return true   // der Empfänger wiederholt den alten Ort, der sagt nichts über das Tempo
            way += step
            driven += (a.speed + b.speed) / 2 * (b.time - a.time)
        }
        val accuracy = VerticalEstimator.median(recent.map { it.accuracy })
        val allowed = way / duration + max(tuning.dopplerCheckTolerance, 2 * accuracy / duration)
        // Beides muss zu schnell sein: der Mittelwert (sonst reicht ein kurzer Versatz) und der neue Wert (sonst träfe es
        // nach dem Fehler noch die ersten richtigen Werte)
        return s.speed <= allowed || driven / duration <= allowed
    }
}
