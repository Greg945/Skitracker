package com.greg.skitracker.core.sensors

import kotlin.math.max
import kotlin.math.min

/**
 * Erkennt Sprünge an der Gesamtbeschleunigung (g): In der Luft spürt das Handy fast nichts, bei der Landung einen Stoß.
 *
 * Ganz schwerelos ist es in der Tasche nie: Der Körper dreht sich, Arme und Beine bewegen sich, das Handy rutscht. Darum zählt
 * der gleitende Median (einzelne Ausreißer stören nicht, die Ränder bleiben scharf), im Mittel deutlich unter 1 g, und danach
 * muss eine Landung folgen. Laufschritte (0,15–0,24 s) bleiben unter der Mindestzeit. Gegenstück zu `JumpDetector.swift`.
 */
class JumpDetector(private val tuning: MotionTuning = MotionTuning.standard) {
    private class Reading(val time: Double, val g: Double)
    private class Flight(val start: Double) {
        var sum = 0.0
        var count = 0
        var lowest = Double.POSITIVE_INFINITY
    }
    private class Landing(val airtime: Double, var peak: Double, val deadline: Double)

    private val recent = ArrayDeque<Reading>()
    private var flight: Flight? = null
    private var landing: Landing? = null

    /** Nimmt eine Messung auf; gibt die Flugzeit (s) zurück, sobald die Landung einen Sprung bestätigt. */
    fun add(time: Double, g: Double): Double? {
        // Lücke (Sensor war aus): Der alte Verlauf gehört nicht zum neuen.
        recent.lastOrNull()?.let { last ->
            if (time - last.time > tuning.jumpMaxSampleGap || time < last.time) {
                recent.clear()
                flight = null
                landing = null
            }
        }
        recent.addLast(Reading(time, g))
        while (time - recent.first().time > tuning.jumpMedianWindow) recent.removeFirst()

        var confirmed: Double? = null
        landing?.let { l ->
            l.peak = max(l.peak, g)
            if (l.peak >= tuning.landingG) {
                confirmed = l.airtime
                landing = null
            } else if (time > l.deadline) landing = null
        }

        // Fast immer steht man fest auf dem Schnee: dann ist nichts zu rechnen.
        if (flight == null && g >= tuning.lightG) return confirmed
        val middle = recent.size / 2
        val median = recent.map { it.g }.sorted()[middle]
        val at = recent[middle].time
        val current = flight
        if (median < tuning.lightG) {
            val f = current ?: Flight(at).also { flight = it }
            f.sum += median
            f.count += 1
            f.lowest = min(f.lowest, median)
        } else if (current != null) {
            flight = null
            val airtime = at - current.start
            if (airtime >= tuning.minAirtime && airtime <= tuning.maxAirtime &&
                current.sum / current.count < tuning.flightMeanG && current.lowest < tuning.flightLowestG
            ) {
                // Der Median hinkt etwas nach, der Stoß kann also schon da gewesen sein.
                val peak = recent.maxOf { it.g }
                if (peak >= tuning.landingG) return airtime
                landing = Landing(airtime, peak, time + tuning.landingWindow)
            }
        }
        return confirmed
    }
}
