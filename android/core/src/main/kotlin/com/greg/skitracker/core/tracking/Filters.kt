package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max

/** Verwirft unbrauchbare GPS-Punkte: schlechte Genauigkeit, Zeitsprünge rückwärts, unmögliche Sprünge. */
@Serializable
class LocationFilter {
    enum class Rejection { ACCURACY, OUT_OF_ORDER, DUPLICATE, JUMP }

    var lastAccepted: LocationReading? = null
        private set
    var rejectedCount = 0
        private set
    /** Letzter Punkt nach einem Sprung und wie viele davon schon zueinander passen (Rückweg nach einem falschen Ort). */
    private var jumpCandidate: LocationReading? = null
    private var jumpCount = 0
    /** Der zuletzt angenommene Punkt liegt nach einem bestätigten Sprung woanders: Die Strecke dorthin ist keine Fahrt. */
    var movedAfterJump = false
        private set

    private var jumpSince: Time? = null
    /** Angenommene Punkte seit dem letzten Sprung: Je mehr, desto sicherer ist der Ort. */
    private var steadyFixes = 0
    /** Letzter gut belegter Ort vor einem bestätigten Sprung. */
    private var beforeJump: LocationReading? = null
    /** Kleine Ortssprünge in Folge ([isHop]). */
    private var hops = 0

    fun accept(r: LocationReading, tuning: TrackingTuning): Rejection? {
        val rejection = check(r, tuning)
        if (rejection == null) {
            val last = lastAccepted
            if (last != null && hops < tuning.maxHops && isHop(last, r, tuning)) {
                hops += 1
                rejectedCount += 1
                return Rejection.JUMP
            }
            // War der neue Ort eben noch ein Sprung und liegt nur durch das Warten im Möglichen, ist es trotzdem keine Fahrt
            val candidate = jumpCandidate
            return take(r, afterJump = candidate != null && r.timestamp > candidate.timestamp && !isJump(candidate, r, tuning))
        }
        if (rejection == Rejection.JUMP) {
            val candidate = jumpCandidate
            val fits = candidate != null && r.timestamp > candidate.timestamp && !isJump(candidate, r, tuning)
            val count = if (fits) jumpCount + 1 else 1
            val since = jumpSince?.takeIf { fits } ?: r.timestamp
            val old = beforeJump
            if (old != null && r.timestamp - old.timestamp <= tuning.jumpReturnTime && !isJump(old, r, tuning)) {
                return take(r, afterJump = true).also { beforeJump = null }
            }
            val established = steadyFixes >= tuning.establishedFixes
            if (count >= tuning.jumpConfirmations && (!established || r.timestamp - since >= tuning.jumpConfirmTime)) {
                val left = lastAccepted
                return take(r, afterJump = true).also { beforeJump = if (established) left else null }
            }
            jumpSince = since
            jumpCandidate = r
            jumpCount = count
        }
        rejectedCount += 1
        return rejection
    }

    private fun take(r: LocationReading, afterJump: Boolean): Rejection? {
        lastAccepted = r
        jumpCandidate = null
        jumpCount = 0
        jumpSince = null
        hops = 0
        steadyFixes = if (afterJump) 1 else steadyFixes + 1
        movedAfterJump = afterJump
        return null
    }

    /** Strecke abzüglich beider Messungenauigkeiten schneller als möglich. */
    private fun isJump(a: LocationReading, b: LocationReading, tuning: TrackingTuning): Boolean {
        val d = GeoMath.distance(a.coordinate, b.coordinate) - a.horizontalAccuracy - b.horizontalAccuracy
        return max(0.0, d) / (b.timestamp - a.timestamp) > tuning.maxPlausibleSpeed
    }

    /** Der Ort springt viel weiter, als das Tempo an beiden Enden hergibt (einzelner Zacken, noch unter [TrackingTuning.maxPlausibleSpeed]). */
    private fun isHop(a: LocationReading, b: LocationReading, tuning: TrackingTuning): Boolean {
        val dt = b.timestamp - a.timestamp
        if (dt > tuning.hopMaxStep) return false
        val speed = max(reliableSpeed(a, tuning) ?: return false, reliableSpeed(b, tuning) ?: return false)
        val d = GeoMath.distance(a.coordinate, b.coordinate) - a.horizontalAccuracy - b.horizontalAccuracy
        return d > tuning.hopSpeedFactor * speed * dt + tuning.hopMargin
    }

    private fun reliableSpeed(r: LocationReading, tuning: TrackingTuning): Double? {
        val accuracy = r.speedAccuracy ?: return null
        return r.speed?.takeIf { it >= 0 && accuracy >= 0 && accuracy <= tuning.maxSpeedAccuracy }
    }

    /** Grob, aber besser als nichts. Orte aus WLAN und Mobilfunk haben kein Tempo: Sie sprängen in der Hütte hin und her. */
    private fun isUsableCoarse(r: LocationReading, tuning: TrackingTuning): Boolean {
        val speed = r.speed ?: return false
        val accuracy = r.speedAccuracy ?: return false
        if (r.horizontalAccuracy > tuning.maxCoarseAccuracy || speed < 0 || accuracy < 0 || accuracy > tuning.maxSpeedAccuracy) return false
        return lastAccepted?.let { r.timestamp - it.timestamp >= tuning.coarseAfter } ?: true
    }

    private fun check(r: LocationReading, tuning: TrackingTuning): Rejection? {
        if (r.horizontalAccuracy < 0 || !r.coordinate.isValid) return Rejection.ACCURACY
        if (r.horizontalAccuracy > tuning.maxHorizontalAccuracy && !isUsableCoarse(r, tuning)) return Rejection.ACCURACY
        val last = lastAccepted ?: return null
        val dt = r.timestamp - last.timestamp
        if (dt < 0) return Rejection.OUT_OF_ORDER
        if (dt == 0.0) return Rejection.DUPLICATE
        return if (isJump(last, r, tuning)) Rejection.JUMP else null
    }
}

/** Zählt Höhenmeter bergauf/bergab mit Hysterese. */
@Serializable
class ElevationCounter {
    var ascent = 0.0
        private set
    var descent = 0.0
        private set
    private var anchor: Double? = null

    fun add(altitude: Double, hysteresis: Double) {
        val a = anchor
        if (a == null) {
            anchor = altitude
            return
        }
        val delta = altitude - a
        if (delta >= hysteresis) {
            ascent += delta; anchor = altitude
        } else if (delta <= -hysteresis) {
            descent -= delta; anchor = altitude
        }
    }

    /** Neuer Bezug (Wechsel Barometer ↔ GPS): Summen bleiben, der nächste Wert ist der neue Anker. */
    fun rebase() {
        anchor = null
    }
}

/**
 * Glättet die Geschwindigkeit nach ihrer gemeldeten Genauigkeit (Kalman-Filter mit einer Größe): Gute Messungen zeigt der
 * Tacho sofort, ungenaue mittelt er. Höchstgeschwindigkeit zählt erst, wenn über mehrere Punkte gehalten.
 */
@Serializable
class SpeedEstimator {
    var current = 0.0
        private set
    var maxSpeed = 0.0
        private set
    private val recent = mutableListOf<Double>()
    /** Unsicherheit von [current] (m²/s²) und Zeit der letzten Messung. */
    private var variance: Double? = null
    private var lastTime: Time? = null

    /** Ob es in dieser Aufnahme schon verlässliches Doppler-Tempo gab. */
    private var hasDoppler = false

    /**
     * [isDoppler] false: Tempo aus GPS-Positionen. Es zählt nur dann fürs Höchsttempo, wenn das Handy (noch) gar kein
     * verlässliches Tempo liefert, denn Positionsfehler sehen wie Tempospitzen aus.
     */
    fun add(rawSpeed: Double, accuracy: Double, time: Time, tuning: TrackingTuning, isDoppler: Boolean = true) {
        val v = max(0.0, rawSpeed)
        val noise = max(accuracy, 0.3).let { it * it }
        val old = variance; val last = lastTime
        if (old != null && last != null) {
            val predicted = old + tuning.speedProcessNoise * tuning.speedProcessNoise * max(0.0, time - last)
            val gain = predicted / (predicted + noise)
            current += gain * (v - current)
            variance = (1 - gain) * predicted
        } else {
            current = v
            variance = noise
        }
        lastTime = time
        if (isDoppler && !hasDoppler) {
            hasDoppler = true
            maxSpeed = 0.0
            recent.clear()
        }
        if (!isDoppler && hasDoppler) {
            recent.clear()
            return
        }
        recent.add(v)
        if (recent.size > tuning.maxSpeedConsecutiveSamples) recent.removeAt(0)
        if (recent.size == tuning.maxSpeedConsecutiveSamples) {
            recent.minOrNull()?.let { maxSpeed = max(maxSpeed, it) }
        }
    }

    /** Nach einer Lücke zählt der alte Wert nicht mehr für die Glättung. */
    fun restartSmoothing() { variance = null }

    fun resetCurrent() {
        current = 0.0
        variance = null
        recent.clear()
    }
}
