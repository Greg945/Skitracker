package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.Serializable
import kotlin.math.hypot
import kotlin.math.max

/**
 * Prüft das Doppler-Tempo auf Sprünge, die beim Skifahren nicht möglich sind (wie `SpeedGate.swift`: Reflexionen an
 * Felswänden, Neustart des Empfangs). [LocationFilter] prüft nur Positionen; das Tempo kann trotzdem falsch sein.
 *
 * Erlaubt ist, was Beschleunigung und Messfehler seit dem letzten gültigen Wert zulassen. Was darüber liegt, zählt
 * erst, wenn mehrere Messungen hintereinander zueinander passen: Dann war der alte Wert falsch.
 */
@Serializable
class SpeedGate {
    @Serializable data class Sample(val time: Time, val speed: Double, val accuracy: Double)

    private var last: Sample? = null
    private var candidate: Sample? = null
    private var candidateCount = 0
    var rejectedCount = 0
        private set

    fun accepts(s: Sample, tuning: TrackingTuning): Boolean {
        val l = last
        if (l == null || s.time - l.time > tuning.maxSpeedCheckGap) return accept(s)
        if (isPossible(l, s, tuning)) return accept(s)
        val c = candidate
        candidateCount = if (c != null && isPossible(c, s, tuning)) candidateCount + 1 else 1
        candidate = s
        if (candidateCount >= tuning.speedOutlierConfirmations) return accept(s)
        rejectedCount += 1
        return false
    }

    private fun accept(s: Sample): Boolean {
        last = s
        candidate = null
        candidateCount = 0
        return true
    }

    companion object {
        /** Ob man in der Zeit dazwischen so viel schneller oder langsamer werden kann. */
        fun isPossible(a: Sample, b: Sample, tuning: TrackingTuning): Boolean {
            val dt = b.time - a.time
            if (dt <= 0) return false
            val noise = 3 * hypot(max(a.accuracy, 0.3), max(b.accuracy, 0.3))
            val change = b.speed - a.speed
            return change <= tuning.maxAcceleration * dt + noise && -change <= tuning.maxDeceleration * dt + noise
        }
    }
}
