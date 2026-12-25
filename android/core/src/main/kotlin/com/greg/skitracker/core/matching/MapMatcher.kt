package com.greg.skitracker.core.matching

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.serialization.Serializable
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Teil eines Abschnitts, der einer Piste bzw. einem Lift zugeordnet ist. */
@Serializable
data class ElementMatch(
    /** `Piste.groupKey` bzw. `Lift.groupKey`; null = abseits jeder bekannten Piste. */
    val key: String?,
    /** Ein OSM-Weg der Gruppe (für Karte und Details). */
    val elementID: String?,
    val startIndex: Int,
    val endIndex: Int,
    /** Gefahrene Strecke in diesem Teil, m. */
    val distance: Double,
    /** Dauer in s und Höchstgeschwindigkeit in m/s dieses Teils. */
    val duration: Double? = null,
    val maxSpeed: Double? = null,
) {
    val averageSpeed: Double? get() = duration?.let { if (it > 0) distance / it else null }
}

/**
 * Ordnet Abfahrten Pisten und Liftfahrten Liften zu: Hidden-Markov-Modell mit Viterbi.
 * Gegenstück zu `Core/Matching/MapMatcher.swift` (gleiche Parameter, gleiches Ergebnis).
 */
class MapMatcher(private val elements: List<Element>, val tuning: Tuning = Tuning()) {
    data class Tuning(
        val radius: Double = 45.0,
        val sigma: Double = 15.0,
        val switchCost: Double = 8.0,
        val offCost: Double = 5.0,
        val sampleSpacing: Double = 10.0,
        val minPartDistance: Double = 120.0,
    )

    data class Element(val id: String, val key: String, val line: List<GeoPoint>)

    private data class Candidate(val key: String, val id: String, val distance: Double)

    private val index = SpatialIndex(elements.map { it.line }, 100.0)

    /** Ordnet die Punkte [range] zu. Ergebnis deckt den ganzen Bereich lückenlos ab. */
    fun match(points: List<TrackPoint>, range: IntRange): List<ElementMatch> {
        // 1. Stichproben
        val samples = mutableListOf(range.first)
        for (i in range.first + 1..range.last) {
            if (GeoMath.distance(points[samples.last()].coordinate, points[i].coordinate) >= tuning.sampleSpacing) {
                samples.add(i)
            }
        }

        // 2. Kandidaten je Stichprobe
        val candidates: List<List<Candidate>> = samples.map { i ->
            val best = mutableMapOf<String, Pair<String, Double>>()
            for (hit in index.query(points[i].coordinate, tuning.radius)) {
                val e = elements[hit.line]
                if (hit.distance < (best[e.key]?.second ?: Double.POSITIVE_INFINITY)) best[e.key] = e.id to hit.distance
            }
            best.map { Candidate(it.key, it.value.first, it.value.second) }.sortedBy { it.key }
        }

        // 3. Viterbi. Zustand 0 = abseits.
        val twoSigma2 = 2 * tuning.sigma * tuning.sigma
        val offEmission = -(tuning.radius * tuning.radius) / twoSigma2
        fun emission(d: Double) = -(d * d) / twoSigma2
        var score = DoubleArray(candidates[0].size + 1).also { s ->
            s[0] = offEmission
            candidates[0].forEachIndexed { j, c -> s[j + 1] = emission(c.distance) }
        }
        val back = mutableListOf(IntArray(score.size))
        for (s in 1 until samples.size) {
            val prevKeys: List<String?> = listOf<String?>(null) + candidates[s - 1].map { it.key }
            val keys: List<String?> = listOf<String?>(null) + candidates[s].map { it.key }
            val next = DoubleArray(keys.size) { Double.NEGATIVE_INFINITY }
            val ptr = IntArray(keys.size)
            for ((j, key) in keys.withIndex()) {
                val e = if (j == 0) offEmission else emission(candidates[s][j - 1].distance)
                for ((k, prev) in prevKeys.withIndex()) {
                    val cost = when {
                        prev == key -> 0.0
                        prev == null || key == null -> tuning.offCost
                        else -> tuning.switchCost
                    }
                    val v = score[k] - cost + e
                    if (v > next[j]) { next[j] = v; ptr[j] = k }
                }
            }
            score = next
            back.add(ptr)
        }
        var state = score.indices.maxByOrNull { score[it] } ?: 0
        val path = IntArray(samples.size)
        for (s in samples.size - 1 downTo 0) {
            path[s] = state
            state = back[s][state]
        }

        // 4. Teile bilden
        var parts = mutableListOf<ElementMatch>()
        for ((s, st) in path.withIndex()) {
            val key = if (st == 0) null else candidates[s][st - 1].key
            val id = if (st == 0) null else candidates[s][st - 1].id
            val start = samples[s]
            val end = if (s + 1 < samples.size) samples[s + 1] - 1 else range.last
            val last = parts.lastOrNull()
            if (last != null && last.key == key) {
                parts[parts.size - 1] = last.copy(endIndex = end)
            } else {
                parts.add(ElementMatch(key, id, start, end, 0.0))
            }
        }
        parts = parts.map { withDistance(it, points) }.toMutableList()

        // 5. Kurze Teile im längeren Nachbarn aufgehen lassen.
        while (parts.size > 1) {
            val i = parts.indices.filter { parts[it].distance < tuning.minPartDistance }
                .minByOrNull { parts[it].distance } ?: break
            val target = when (i) {
                0 -> 1
                parts.size - 1 -> i - 1
                else -> if (parts[i - 1].distance >= parts[i + 1].distance) i - 1 else i + 1
            }
            val lo = min(i, target)
            val hi = max(i, target)
            val merged = parts[target].copy(startIndex = parts[lo].startIndex, endIndex = parts[hi].endIndex)
            for (k in hi downTo lo) parts.removeAt(k)
            parts.add(lo, withDistance(merged, points))
            var j = 1
            while (j < parts.size) {
                if (parts[j].key == parts[j - 1].key) {
                    parts[j - 1] = withDistance(parts[j - 1].copy(endIndex = parts[j].endIndex), points)
                    parts.removeAt(j)
                } else {
                    j += 1
                }
            }
        }
        return parts
    }

    private fun withDistance(m: ElementMatch, points: List<TrackPoint>): ElementMatch {
        var d = 0.0
        for (k in m.startIndex until m.endIndex) d += GeoMath.distance(points[k].coordinate, points[k + 1].coordinate)
        return m.copy(distance = d)
    }

    /**
     * Piste am letzten Punkt (iOS 4.62); null abseits, im Lift und solange die Abfahrt erst beginnt. Nach der Abfahrt bleibt sie stehen,
     * bis man die Piste verlässt oder in den Lift steigt. [segments]: Abschnitte dieser Punkte bis jetzt.
     */
    fun currentPiste(points: List<TrackPoint>, segments: List<Segment>): String? {
        val i = segments.indexOfLast { it.kind == SegmentKind.RUN }
        if (i < 0 || segments.drop(i).any { it.kind == SegmentKind.LIFT || it.kind == SegmentKind.QUEUE }) return null
        val end = segments.last().endIndex
        val start = segments[i].startIndex
        if (end >= points.size || end - start < MIN_LIVE_POINTS) return null
        return match(points, max(start, end - LIVE_POINTS)..end).lastOrNull()?.key
    }

    companion object {
        /** So viele Punkte zurück reichen für die Piste von jetzt. */
        private const val LIVE_POINTS = 60
        private const val MIN_LIVE_POINTS = 10

        /** Für „auf welcher Piste bin ich gerade“: kürzere Teile gelten schon, sonst käme eine Abzweigung über 100 m zu spät. */
        fun livePistes(resort: Resort) = MapMatcher(
            resort.pistes.filter { !it.isArea }.map { Element(it.id, it.groupKey, it.line) }, Tuning(minPartDistance = 30.0),
        )

        fun pistes(resort: Resort) = MapMatcher(
            resort.pistes.filter { !it.isArea }.map { Element(it.id, it.groupKey, it.line) },
        )

        fun lifts(resort: Resort) = MapMatcher(
            resort.lifts.map { Element(it.id, it.groupKey, it.line) },
            Tuning(radius = 60.0, sigma = 20.0, switchCost = 6.0, offCost = 4.0, sampleSpacing = 15.0, minPartDistance = 150.0),
        )
    }
}

/** Raster-Index über Liniensegmente für schnelle Abstandssuche. */
class SpatialIndex(lines: List<List<GeoPoint>>, private val cellSize: Double) {
    data class Hit(val line: Int, val distance: Double)

    private class Seg(val line: Int, val ax: Double, val ay: Double, val bx: Double, val by: Double)

    private val projection = LocalProjection(lines.firstOrNull { it.isNotEmpty() }?.first() ?: GeoPoint(0.0, 0.0))
    private val cells = HashMap<Long, MutableList<Int>>()
    private val segments = ArrayList<Seg>()

    init {
        for ((li, line) in lines.withIndex()) {
            val pts = line.map { projection.project(it) }
            for (k in 1 until pts.size) {
                val a = pts[k - 1]
                val b = pts[k]
                val idx = segments.size
                segments.add(Seg(li, a.east, a.north, b.east, b.north))
                val x0 = floor(min(a.east, b.east) / cellSize).toInt()
                val x1 = floor(max(a.east, b.east) / cellSize).toInt()
                val y0 = floor(min(a.north, b.north) / cellSize).toInt()
                val y1 = floor(max(a.north, b.north) / cellSize).toInt()
                for (x in x0..x1) for (y in y0..y1) cells.getOrPut(key(x, y)) { mutableListOf() }.add(idx)
            }
        }
    }

    /** Alle Linien innerhalb [radius], je Linie der kleinste Abstand. */
    fun query(p: GeoPoint, radius: Double): List<Hit> {
        val q = projection.project(p)
        val x0 = floor((q.east - radius) / cellSize).toInt()
        val x1 = floor((q.east + radius) / cellSize).toInt()
        val y0 = floor((q.north - radius) / cellSize).toInt()
        val y1 = floor((q.north + radius) / cellSize).toInt()
        val best = HashMap<Int, Double>()
        for (x in x0..x1) for (y in y0..y1) {
            for (idx in cells[key(x, y)] ?: continue) {
                val s = segments[idx]
                val d = distance(q.east, q.north, s)
                if (d <= radius && d < (best[s.line] ?: Double.POSITIVE_INFINITY)) best[s.line] = d
            }
        }
        return best.map { Hit(it.key, it.value) }
    }

    private fun key(x: Int, y: Int): Long = (x.toLong() shl 32) or (y.toLong() and 0xFFFFFFFFL)

    private fun distance(px: Double, py: Double, s: Seg): Double {
        val dx = s.bx - s.ax
        val dy = s.by - s.ay
        val len2 = dx * dx + dy * dy
        val t = if (len2 > 0) max(0.0, min(1.0, ((px - s.ax) * dx + (py - s.ay) * dy) / len2)) else 0.0
        val ex = s.ax + t * dx - px
        val ey = s.ay + t * dy - py
        return sqrt(ex * ex + ey * ey)
    }
}

/** Was auf der Karte angetippt wurde. */
sealed interface MapSelection {
    val id: String

    data class PisteSelection(val piste: Piste) : MapSelection {
        override val id get() = "p" + piste.id
    }

    data class LiftSelection(val lift: Lift) : MapSelection {
        override val id get() = "l" + lift.id
    }
}

/** Findet die Piste oder den Lift an einer angetippten Stelle (Abstand zur Linie). */
class ElementPicker(resort: Resort) {
    private val lifts = resort.lifts.filter { it.line.size >= 2 }
    private val pistes = resort.pistes.filter { !it.isArea && it.line.size >= 2 }
    private val liftIndex = SpatialIndex(lifts.map { it.line }, 100.0)
    private val pisteIndex = SpatialIndex(pistes.map { it.line }, 100.0)

    /** Nächstes Element innerhalb [radius] Metern. Ein Lift gewinnt, solange er nicht deutlich weiter weg ist. */
    fun pick(point: GeoPoint, radius: Double): MapSelection? {
        val lift = liftIndex.query(point, radius).minByOrNull { it.distance }
        val piste = pisteIndex.query(point, radius).minByOrNull { it.distance }
        return when {
            lift != null && piste != null ->
                if (lift.distance <= piste.distance * 1.5 + radius * 0.1) MapSelection.LiftSelection(lifts[lift.line])
                else MapSelection.PisteSelection(pistes[piste.line])
            lift != null -> MapSelection.LiftSelection(lifts[lift.line])
            piste != null -> MapSelection.PisteSelection(pistes[piste.line])
            else -> null
        }
    }
}
