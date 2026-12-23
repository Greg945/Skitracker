package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import kotlin.math.ceil
import kotlin.math.max

/** Pisten-Fortschritt wie „34 % · 109 von 322 Pisten · noch 52 bis 50 %“ (wie `PisteProgress.swift`). */
data class LevelProgress(val level: PisteCollection.Level, val done: Int, val total: Int) {
    val progress: Double get() = if (total > 0) done.toDouble() / total else 0.0
}

/** Nächste Schwelle (0,1 / 0,25 / 0,5 / 0,75 / 1) und wie viele Pisten bis dahin fehlen. */
data class Milestone(val target: Double, val missing: Int)

val PISTE_MILESTONES = listOf(0.1, 0.25, 0.5, 0.75, 1.0)

/** Fortschritt je Farbe in Pistenplan-Reihenfolge, leere Farben weggelassen. */
val PisteCollection.levels: List<LevelProgress>
    get() = PisteCollection.Level.entries.mapNotNull { level ->
        val all = items(level)
        if (all.isEmpty()) null else LevelProgress(level, all.count { it.driven }, all.size)
    }

/** Nächste Schwelle, die noch nicht erreicht ist; null, wenn alles gefahren ist. */
val PisteCollection.nextMilestone: Milestone?
    get() {
        if (items.isEmpty()) return null
        for (target in PISTE_MILESTONES) if (progress < target) {
            val needed = ceil(target * items.size).toInt()
            return Milestone(target, max(1, needed - drivenCount))
        }
        return null
    }

/** Nächstgelegene noch nicht gefahrene Piste (Abstand zum nächsten Punkt ihrer Linie). */
fun PisteCollection.nearestUndriven(
    point: GeoPoint, resort: Resort, allowed: Set<PisteCollection.Level> = PisteCollection.Level.entries.toSet(),
    /** Heute geschlossene Pisten (`groupKey`). */
    excluding: Set<String> = emptySet(),
): Pair<PisteCollection.Item, Double>? {
    val open = items.filter { !it.driven && it.key !in excluding && it.level != null && it.level in allowed }.associateBy { it.key }
    if (open.isEmpty()) return null
    var best: Pair<PisteCollection.Item, Double>? = null
    for (piste in resort.pistes) {
        if (piste.isArea) continue
        val item = open[piste.groupKey] ?: continue
        for (p in piste.line) {
            val d = GeoMath.distance(point, p)
            if (d < (best?.second ?: Double.POSITIVE_INFINITY)) best = item to d
        }
    }
    return best
}

/** Pisten, die an einem Tag zum ersten Mal gefahren wurden (für „+4 neue Pisten“). */
fun newPisteKeys(dayKeys: Set<String>, earlier: Set<String>): Set<String> = dayKeys - earlier
