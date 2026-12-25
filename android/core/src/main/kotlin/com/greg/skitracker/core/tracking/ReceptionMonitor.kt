package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import kotlin.math.exp
import kotlin.math.min

/**
 * Merkt anhaltend schlechten GPS-Empfang während der Fahrt (wie `ReceptionMonitor.swift`, iOS 4.70). Einzelne schlechte Orte und Lifte
 * (dort drosselt die Akku-Steuerung das GPS absichtlich) zählen nicht.
 */
class ReceptionMonitor(private val tuning: Tuning = Tuning()) {
    data class Tuning(
        /** Ab dieser mittleren Genauigkeit ist der Empfang schlecht, m; wieder gut erst unter dem zweiten Wert. */
        val poor: Double = 25.0,
        val recovered: Double = 18.0,
        /** Zeitkonstante des Mittels, s Fahrt. */
        val window: Double = 90.0,
        /** So viel Fahrt braucht das erste Urteil, s. */
        val minObserved: Double = 90.0,
        /** Längere Abstände zwischen zwei Orten zählen nur so lang, s. */
        val maxStep: Double = 5.0,
        /** Ein Ort zählt höchstens als so ungenau, m, sonst beherrscht ein einziger das Mittel. Gilt auch für ungültige. */
        val limit: Double = 80.0,
    )

    private var mean: Double? = null
    private var observed = 0.0
    private var last: Time? = null
    /** Mittlere Genauigkeit in m, solange der Empfang schlecht ist; sonst null. */
    var poorAccuracy: Double? = null
        private set

    fun add(accuracy: Double, time: Time, isRiding: Boolean) {
        val before = last
        last = if (isRiding) time else null
        if (!isRiding || before == null || time <= before) return
        val step = min(time - before, tuning.maxStep)
        val value = if (accuracy < 0) tuning.limit else min(accuracy, tuning.limit)
        val old = mean ?: value
        val new = old + (1 - exp(-step / tuning.window)) * (value - old)
        mean = new
        observed += step
        if (observed < tuning.minObserved) return
        poorAccuracy = new.takeIf { it >= if (poorAccuracy == null) tuning.poor else tuning.recovered }
    }
}
