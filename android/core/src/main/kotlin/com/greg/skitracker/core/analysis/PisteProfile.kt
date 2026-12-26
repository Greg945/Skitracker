package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Höhenprofil einer Piste von oben nach unten, aus den Pistenlinien und dem Geländemodell. Eigene Fahrten braucht es dafür nicht.
 *
 * Eine Nummer besteht oft aus mehreren Wegen mit Varianten und Abzweigen. Gesucht wird darin die längste durchgehende Abfahrt; was
 * sie nicht berührt, wird zu weiteren Profilen (wie `PisteProfile.swift`).
 */
data class PisteProfile(
    val samples: List<Sample>,
    /** Größtes mittleres Gefälle auf 100 m, Prozent. */
    val steepest: Double,
    /** Mitte des steilsten Stücks, m ab oben. */
    val steepestAt: Double,
    /** Längstes Flachstück, m ab oben; null = keins. */
    val flat: ClosedFloatingPointRange<Double>?,
) {
    /** [distance]: Strecke ab dem oberen Ende (m). [gradient]: Gefälle an dieser Stelle in Prozent, bergauf negativ. */
    data class Sample(val distance: Double, val altitude: Double, val gradient: Double, val coordinate: GeoPoint)

    /** Steilheit wie bei der Einstufung von Pisten üblich: blau bis 25 %, rot bis 40 %, darüber schwarz. */
    enum class Steepness {
        EASY, MEDIUM, STEEP;

        companion object {
            fun of(gradient: Double) = if (gradient <= 25) EASY else if (gradient <= 40) MEDIUM else STEEP
        }
    }

    data class Tuning(
        /** Abstand der Stützstellen, m. */
        val step: Double = 20.0,
        /** Glättung nach jeder Seite in Stützstellen: Das Geländemodell ist auf rund ± 1 m genau. */
        val smoothing: Int = 2,
        /** So nah müssen zwei Wege beieinander liegen, damit man vom einen auf den anderen fährt, m. */
        val joint: Double = 60.0,
        /** Ein Wechsel muss mindestens so viel Strecke bringen, sonst springt das Profil zwischen parallelen Spuren, m. */
        val jointCost: Double = 80.0,
        /** Kürzere Reste bekommen kein eigenes Profil, m. */
        val minLength: Double = 250.0,
        val maxProfiles: Int = 4,
        /** Länge für das steilste Stück, m. */
        val steepestOver: Double = 100.0,
        /** Flacher als so viel Prozent braucht man Schwung. */
        val flat: Double = 6.0,
        /** Kürzere Flachstücke stören nicht, m. */
        val minFlat: Double = 120.0,
    )

    val length: Double get() = samples.lastOrNull()?.distance ?: 0.0
    val top: Double get() = samples.firstOrNull()?.altitude ?: 0.0
    val bottom: Double get() = samples.lastOrNull()?.altitude ?: 0.0
    val gradient: Double get() = if (length > 0) (top - bottom) / length * 100 else 0.0

    fun nearest(distance: Double): Sample? = samples.minByOrNull { abs(it.distance - distance) }

    /** Anteil der Strecke je Steilheit. */
    val shares: Map<Steepness, Double>
        get() = samples.groupingBy { Steepness.of(it.gradient) }.eachCount().mapValues { it.value.toDouble() / samples.size }

    private class Node(
        val point: GeoPoint,
        val altitude: Double,
        val way: Int,
        /** Fällt entlang jedes Weges streng, auch wo die Piste kurz ansteigt. So kann kein Kreis entstehen. */
        val order: Double,
        var isUsed: Boolean = false,
    )

    companion object {
        /** Das längste Profil zuerst. Leer, wenn die Piste keine Linie mit Höhen hat. */
        fun all(pistes: List<Piste>, terrain: ElevationModel?, tuning: Tuning = Tuning()): List<PisteProfile> {
            val nodes = nodes(pistes, tuning)
            val result = mutableListOf<PisteProfile>()
            while (result.size < tuning.maxProfiles) {
                val points = longestDescent(nodes, tuning)?.map { nodes[it] } ?: break
                if (length(points) < (if (result.isEmpty()) tuning.step * 3 else tuning.minLength)) break
                result += profile(points, terrain, tuning) ?: break
                // Auch die Spuren direkt daneben sind damit gezeigt.
                for (n in nodes) if (!n.isUsed) n.isUsed = points.any { GeoMath.distance(it.point, n.point) < tuning.joint }
            }
            return result
        }

        /** Länge der längsten durchgehenden Abfahrt einer Piste, m. Ohne Höhen der längste einzelne Weg; null ohne Linie. */
        fun fullLength(pistes: List<Piste>): Double? =
            all(pistes, terrain = null, Tuning(maxProfiles = 1)).firstOrNull()?.length
                ?: pistes.filter { !it.isArea && it.length > 0 }.maxOfOrNull { it.length }

        /** Profil entlang einer fertigen Linie, z. B. eines Schritts der Navigation. null ohne Gelände oder unter 60 m. */
        fun along(line: List<GeoPoint>, terrain: ElevationModel, tuning: Tuning = Tuning()): PisteProfile? {
            val nodes = line.map { p -> Node(p, terrain.elevation(p.latitude, p.longitude) ?: return null, way = 0, order = 0.0) }
            return if (nodes.size < 2) null else profile(nodes, terrain, tuning)
        }

        private fun length(nodes: List<Node>) = nodes.zipWithNext { a, b -> GeoMath.distance(a.point, b.point) }.sum()

        private fun between(a: GeoPoint, b: GeoPoint, f: Double) =
            GeoPoint(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f)

        /** Alle Wege bergab ausgerichtet und auf `step` verdichtet. */
        private fun nodes(pistes: List<Piste>, tuning: Tuning): List<Node> {
            val nodes = mutableListOf<Node>()
            pistes.filter { !it.isArea }.forEachIndexed { way, p ->
                var heights = p.elevations?.takeIf { it.size == p.line.size && it.size >= 2 } ?: return@forEachIndexed
                var line = p.line
                if (heights.first() < heights.last()) { line = line.reversed(); heights = heights.reversed() }
                var order = Double.POSITIVE_INFINITY
                fun add(point: GeoPoint, altitude: Double) {
                    order = min(order - 0.01, altitude)
                    nodes += Node(point, altitude, way, order)
                }
                add(line[0], heights[0])
                for (i in 1 until line.size) {
                    val parts = max(1, ceil(GeoMath.distance(line[i - 1], line[i]) / tuning.step).toInt())
                    for (k in 1..parts) {
                        val f = k.toDouble() / parts
                        add(between(line[i - 1], line[i], f), heights[i - 1] + (heights[i] - heights[i - 1]) * f)
                    }
                }
            }
            return nodes
        }

        /** Längster Weg bergab durch die noch freien Stellen. */
        private fun longestDescent(nodes: List<Node>, tuning: Tuning): List<Int>? {
            val open = nodes.indices.filter { !nodes[it].isUsed }.sortedBy { nodes[it].order }   // von unten nach oben
            val best = DoubleArray(nodes.size)
            val next = IntArray(nodes.size) { -1 }
            open.forEachIndexed { position, i ->
                val n = nodes[i]
                if (i + 1 < nodes.size && nodes[i + 1].way == n.way && !nodes[i + 1].isUsed) {
                    best[i] = GeoMath.distance(n.point, nodes[i + 1].point) + best[i + 1]
                    next[i] = i + 1
                }
                for (k in 0 until position) {
                    val j = open[k]
                    if (nodes[j].way == n.way || best[j] - tuning.jointCost <= best[i] || nodes[j].order >= n.order) continue
                    if (GeoMath.distance(n.point, nodes[j].point) > tuning.joint) continue
                    best[i] = best[j] - tuning.jointCost
                    next[i] = j
                }
            }
            val start = open.maxByOrNull { best[it] }?.takeIf { best[it] > 0 } ?: return null
            return generateSequence(start) { next[it].takeIf { n -> n >= 0 } }.toList()
        }

        private fun profile(nodes: List<Node>, terrain: ElevationModel?, tuning: Tuning): PisteProfile? {
            // Gleichmäßige Stützstellen entlang des Weges
            val points = mutableListOf(nodes[0].point to nodes[0].altitude)
            var travelled = 0.0
            var due = tuning.step
            for ((a, b) in nodes.zipWithNext()) {
                val d = GeoMath.distance(a.point, b.point)
                while (d > 0 && due <= travelled + d) {
                    val f = (due - travelled) / d
                    points += between(a.point, b.point, f) to a.altitude + (b.altitude - a.altitude) * f
                    due += tuning.step
                }
                travelled += d
            }
            if (points.size < 3) return null
            val raw = points.map { (p, altitude) -> terrain?.elevation(p.latitude, p.longitude) ?: altitude }
            val count = raw.size
            val smooth = raw.indices.map { i ->
                val r = minOf(tuning.smoothing, i, count - 1 - i)   // an den Enden schmaler, damit Start und Ziel stimmen
                raw.subList(i - r, i + r + 1).average()
            }
            val samples = smooth.indices.map { i ->
                val a = max(0, i - 1)
                val b = min(count - 1, i + 1)
                Sample(i * tuning.step, smooth[i], (smooth[a] - smooth[b]) / ((b - a) * tuning.step) * 100, points[i].first)
            }
            val window = min(count - 1, max(1, (tuning.steepestOver / tuning.step).roundToInt()))
            val steepest = (0 until count - window).maxByOrNull { smooth[it] - smooth[it + window] } ?: 0
            return PisteProfile(
                samples,
                steepest = (smooth[steepest] - smooth[steepest + window]) / (window * tuning.step) * 100,
                steepestAt = (steepest + window / 2.0) * tuning.step,
                flat = longestFlat(samples, tuning),
            )
        }

        /** Das Ende zählt nicht: Vor der Talstation läuft jede Piste flach aus. */
        private fun longestFlat(samples: List<Sample>, tuning: Tuning): ClosedFloatingPointRange<Double>? {
            var best: ClosedFloatingPointRange<Double>? = null
            var start: Double? = null
            for (s in samples) {
                if (s.gradient < tuning.flat) { start = start ?: s.distance; continue }
                val from = start
                if (from != null && s.distance - from >= tuning.minFlat && s.distance - from > (best?.let { it.endInclusive - it.start } ?: 0.0)) {
                    best = from..s.distance
                }
                start = null
            }
            return best
        }
    }
}
