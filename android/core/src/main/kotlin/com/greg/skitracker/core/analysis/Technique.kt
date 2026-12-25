package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.sensors.MotionTuning
import com.greg.skitracker.core.tracking.isDownhillRide
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Technik-Analyse einer Abfahrt aus dem GPS-Track. Gegenstück zu `TurnAnalysis.swift`. */
data class TurnAnalysis(
    val turns: Int,
    val distance: Double,
    val averageTurnLength: Double?,
    /** Gleichmäßigkeit 0–100 %. */
    val rhythm: Double?,
    /** Mittlere Ausladung zur Seite, m. */
    val averageWidth: Double?,
    /** Anteil gerade gefahren, 0–1. */
    val straightShare: Double,
) {
    data class Tuning(
        val spacing: Double = 4.0,
        val window: Double = 80.0,
        val minOffset: Double = 2.0,
        val minDistance: Double = 150.0,
    )

    enum class Style(val title: String) {
        SHORT_TURNS("Kurzschwünge"),
        MEDIUM_TURNS("Mittlere Schwünge"),
        LONG_TURNS("Weite Schwünge (Carving)"),
        STRAIGHT("Meist gerade (Schuss)"),
    }

    val turnsPer100m: Double get() = if (distance > 0) turns / distance * 100 else 0.0

    val style: Style
        get() {
            val len = averageTurnLength
            if (len == null || straightShare >= 0.6) return Style.STRAIGHT
            return when {
                len < 15 -> Style.SHORT_TURNS
                len < 35 -> Style.MEDIUM_TURNS
                else -> Style.LONG_TURNS
            }
        }

    companion object {
        fun analyze(points: List<TrackPoint>, tuning: Tuning = Tuning()): TurnAnalysis? {
            if (points.size < 5) return null
            val mid = points[points.size / 2]
            val proj = LocalProjection(mid.coordinate)
            // 1. Gleichmäßig nach Strecke abtasten
            val xy = mutableListOf<Pair<Double, Double>>()
            var carry = 0.0
            var prev: Pair<Double, Double>? = null
            var total = 0.0
            for (p in points) {
                val q = proj.project(p.coordinate)
                val cur = q.east to q.north
                val a = prev
                if (a == null) {
                    xy.add(cur); prev = cur; continue
                }
                var d = hypot(cur.first - a.first, cur.second - a.second)
                if (d > 150) {
                    prev = cur; continue
                }
                total += d
                var start: Pair<Double, Double> = a
                while (carry + d >= tuning.spacing) {
                    val t = (tuning.spacing - carry) / d
                    start = (start.first + (cur.first - start.first) * t) to (start.second + (cur.second - start.second) * t)
                    xy.add(start)
                    d = hypot(cur.first - start.first, cur.second - start.second)
                    carry = 0.0
                }
                carry += d
                prev = cur
            }
            if (total < tuning.minDistance || xy.size < 5) return null
            // 2. Falllinie = gleitender Mittelwert; Abweichung quer zur Laufrichtung
            val half = max(1, (tuning.window / tuning.spacing / 2).toInt())
            val px = DoubleArray(xy.size + 1)
            val py = DoubleArray(xy.size + 1)
            for (i in xy.indices) {
                px[i + 1] = px[i] + xy[i].first; py[i + 1] = py[i] + xy[i].second
            }
            fun center(i: Int): Pair<Double, Double> {
                val lo = max(0, i - half)
                val hi = min(xy.size - 1, i + half)
                val n = (hi - lo + 1).toDouble()
                return (px[hi + 1] - px[lo]) / n to (py[hi + 1] - py[lo]) / n
            }
            val offsets = DoubleArray(xy.size)
            for (i in xy.indices) {
                val c = center(i)
                val a = center(max(0, i - 1))
                val b = center(min(xy.size - 1, i + 1))
                var dx = b.first - a.first
                var dy = b.second - a.second
                val len = hypot(dx, dy)
                if (len <= 1e-6) {
                    offsets[i] = 0.0; continue
                }
                dx /= len; dy /= len
                offsets[i] = -(xy[i].first - c.first) * dy + (xy[i].second - c.second) * dx
            }
            // 3. Seitenwechsel mit Hysterese zählen
            var side = 0
            val turnStarts = mutableListOf<Int>()
            val peaks = mutableListOf<Double>()
            var peak = 0.0
            for ((i, o) in offsets.withIndex()) {
                if (o > tuning.minOffset && side <= 0) {
                    if (side != 0) peaks.add(peak)
                    side = 1; turnStarts.add(i); peak = 0.0
                } else if (o < -tuning.minOffset && side >= 0) {
                    if (side != 0) peaks.add(peak)
                    side = -1; turnStarts.add(i); peak = 0.0
                }
                peak = max(peak, abs(o))
            }
            val turns = max(0, turnStarts.size - 1)
            val lengths = turnStarts.zipWithNext { a, b -> (b - a) * tuning.spacing }
            val straightLimit = 80.0
            val straight = lengths.filter { it > straightLimit }.sum() +
                (turnStarts.firstOrNull() ?: xy.size) * tuning.spacing +
                (xy.size - 1 - (turnStarts.lastOrNull() ?: (xy.size - 1))) * tuning.spacing
            val normal = lengths.filter { it <= straightLimit }
            var rhythm: Double? = null
            var avg: Double? = null
            if (normal.size >= 3) {
                val m = normal.sum() / normal.size
                val sd = sqrt(normal.sumOf { (it - m) * (it - m) } / normal.size)
                rhythm = max(0.0, min(100.0, 100 * (1 - sd / m)))
                avg = m
            }
            val width = if (peaks.isEmpty()) null else peaks.sum() / peaks.size
            return TurnAnalysis(turns, total, avg, rhythm, width, min(1.0, straight / max(total, 1.0)))
        }
    }
}

/** Technik einer Abfahrt aus den Bewegungssensoren. Gegenstück zu `MotionTechnique.swift`. */
data class MotionTechnique(
    val coverage: Double,
    val turns: Int,
    val maxLean: Double,
    val averageLean: Double,
    val leftLean: Double?,
    val rightLean: Double?,
    val carvingShare: Double,
    val maxG: Double,
    val jumps: List<Jump>,
) {
    data class Jump(
        val index: Int, val time: Time, val airtime: Double, val height: Double, val distance: Double,
        /** Höchste G-Kraft in der Sekunde der Landung. */
        val landingG: Double? = null,
        /** Höhe aus der fusionierten Bahn statt aus der Flugzeit. */
        val fromFusion: Boolean = false,
    )

    val longestJump: Jump? get() = jumps.maxByOrNull { it.airtime }

    /** Sprunghöhen aus der fusionierten senkrechten Bahn übernehmen (wo sie sich bestimmen lassen). */
    fun refineJumps(run: com.greg.skitracker.core.fusion.FusedRun): MotionTechnique = copy(
        jumps = jumps.map { j ->
            TurnSegmentation.jumpHeight(run, j.time, j.airtime)?.let { j.copy(height = it, fromFusion = true) } ?: j
        },
    )

    /** Links/Rechts-Unterschied der Spitzenwinkel, Grad (positiv = links stärker). */
    val sideBalance: Double? get() = if (leftLean != null && rightLean != null) leftLean - rightLean else null

    companion object {
        /** Aufkantwinkel eines Punktes in Grad, mit Vorzeichen (positiv = Linkskurve). */
        fun lean(p: TrackPoint, tuning: MotionTuning = MotionTuning.standard): Double? {
            val m = p.motion ?: return null
            // Neue Punkte (Codec v3+) haben die zeitgleich gerechnete Kurvenlage; ältere nehmen Spitze × Tempo.
            if (m.lean != null || m.meanYawRate != null) return m.lean
            if (p.speed < tuning.minLeanSpeed) return null
            val lateral = p.speed * m.yawRate
            val angle = atan(abs(lateral) / 9.81) * 180 / Math.PI
            return min(angle, 75.0) * (if (m.yawRate >= 0) 1 else -1)
        }

        /** Technik einer Abfahrt. Ein Punkt trägt die Werte seit dem vorigen, darum gehört der Punkt nach dem Ende noch dazu
         *  (Landung im letzten Augenblick). null auch, wenn der Abschnitt nicht zu den Punkten passt. */
        fun analyze(segment: com.greg.skitracker.core.tracking.Segment, points: List<TrackPoint>, tuning: MotionTuning = MotionTuning.standard): MotionTechnique? {
            if (segment.startIndex !in points.indices || segment.endIndex !in points.indices || segment.startIndex > segment.endIndex) return null
            return analyze(points.subList(segment.startIndex, minOf(segment.endIndex + 1, points.size - 1) + 1), segment.startIndex, tuning)
        }

        /** [offset] = Index des ersten Punkts im Tages-Array (für Sprung-Indizes). */
        fun analyze(points: List<TrackPoint>, offset: Int = 0, tuning: MotionTuning = MotionTuning.standard): MotionTechnique? {
            val withMotion = points.filter { it.motion != null }
            if (points.isEmpty() || withMotion.size < 5) return null
            val coverage = withMotion.size.toDouble() / points.size
            if (coverage < 0.3) return null

            val peaks = mutableListOf<Double>()
            var current: Double? = null
            for (p in points) {
                val lean = lean(p, tuning)
                if (lean == null || abs(lean) < tuning.minTurnLean) {
                    current?.let { peaks.add(it); current = null }
                    continue
                }
                val c = current
                if (c != null && (c >= 0) == (lean >= 0)) {
                    if (abs(lean) > abs(c)) current = lean
                } else {
                    if (c != null) peaks.add(c)
                    current = lean
                }
            }
            current?.let { peaks.add(it) }

            val switches = withMotion.sumOf { it.motion?.turnSwitches ?: 0 }
            val turns = max(peaks.size, if (switches > 0) switches + 1 else 0)
            val magnitudes = peaks.map { abs(it) }
            val left = peaks.filter { it > 0 }
            val right = peaks.filter { it < 0 }.map { abs(it) }
            fun mean(v: List<Double>) = if (v.isEmpty()) null else v.average()

            val jumps = points.withIndex().mapNotNull { (i, p) ->
                val air = p.motion?.airtime ?: return@mapNotNull null
                if (air <= 0) return@mapNotNull null
                Jump(offset + i, p.timestamp, air, 9.81 * air * air / 8, p.speed * air, p.motion.maxG)
            }
            return MotionTechnique(
                coverage = coverage, turns = turns,
                maxLean = magnitudes.maxOrNull() ?: 0.0, averageLean = mean(magnitudes) ?: 0.0,
                leftLean = mean(left), rightLean = mean(right),
                carvingShare = if (magnitudes.isEmpty()) 0.0
                else magnitudes.count { it >= tuning.carvingLean }.toDouble() / magnitudes.size,
                maxG = withMotion.mapNotNull { it.motion?.maxG }.maxOrNull() ?: 1.0,
                jumps = jumps,
            )
        }
    }
}

/** Technik-Werte während der Aufnahme, Punkt für Punkt fortgeschrieben. */
data class LiveTechnique(
    val currentLean: Double? = null,
    val currentG: Double? = null,
    /** Kurvenradius des letzten Punkts, m (null = geradeaus oder zu langsam). */
    val currentRadius: Double? = null,
    val lastMotion: Time? = null,
    val lastPoint: Time? = null,
    val maxLean: Double = 0.0,
    val maxG: Double = 0.0,
    val turns: Int = 0,
    val jumps: Int = 0,
    val longestAirtime: Double = 0.0,
    val lastJumpAirtime: Double? = null,
    val lastJumpTime: Time? = null,
) {
    val hasData: Boolean get() = lastMotion != null

    fun isCurrent(maxAge: Double = 5.0): Boolean {
        val m = lastMotion ?: return false
        val p = lastPoint ?: return false
        return p - m <= maxAge
    }

    fun adding(p: TrackPoint, tuning: MotionTuning = MotionTuning.standard): LiveTechnique {
        val m = p.motion ?: return copy(lastPoint = p.timestamp)
        val lean = MotionTechnique.lean(p, tuning)
        val jumped = m.airtime > 0
        return copy(
            lastPoint = p.timestamp,
            lastMotion = p.timestamp,
            currentLean = lean,
            currentG = m.maxG,
            currentRadius = m.radius,
            maxLean = if (lean != null) max(maxLean, abs(lean)) else maxLean,
            turns = turns + if (p.speed >= tuning.minLeanSpeed) m.turnSwitches else 0,
            maxG = max(maxG, m.maxG),
            jumps = jumps + if (jumped) 1 else 0,
            longestAirtime = if (jumped) max(longestAirtime, m.airtime) else longestAirtime,
            lastJumpAirtime = if (jumped) m.airtime else lastJumpAirtime,
            lastJumpTime = if (jumped) p.timestamp else lastJumpTime,
        )
    }

    companion object {
        fun of(points: List<TrackPoint>, tuning: MotionTuning = MotionTuning.standard): LiveTechnique =
            points.fold(LiveTechnique()) { acc, p -> acc.adding(p, tuning) }
    }
}

/** Wartezeiten an den Liften aus den eigenen Skitagen. Gegenstück zu `WaitTimes.swift`. */
class WaitTimes(days: List<DayInput>, zone: ZoneId = ZoneId.systemDefault()) {
    data class Sample(val date: Time, val hour: Int, val wait: Double, val dayID: String)

    data class LiftStats(val key: String, val samples: List<Sample>) {
        val count: Int get() = samples.size
        val average: Double get() = samples.sumOf { it.wait } / max(count, 1)
        val median: Double
            get() {
                val s = samples.map { it.wait }.sorted()
                if (s.isEmpty()) return 0.0
                return if (s.size % 2 == 1) s[s.size / 2] else (s[s.size / 2 - 1] + s[s.size / 2]) / 2
            }
        val longest: Double get() = samples.maxOfOrNull { it.wait } ?: 0.0
        val byHour: Map<Int, Double> get() = average(samples)
    }

    val lifts: List<LiftStats>
    val byHour: Map<Int, Double>
    /** Liftfahrten je Stunde. */
    val ridesByHour: Map<Int, Int>
    var total = 0.0
        private set
    var liftRides = 0
        private set

    init {
        val perLift = mutableMapOf<String, MutableList<Sample>>()
        val all = mutableListOf<Sample>()
        for (day in days) {
            for ((i, s) in day.segments.withIndex()) {
                if (s.kind != SegmentKind.LIFT || s.isDownhillRide) continue
                val wait = if (i > 0 && day.segments[i - 1].kind == SegmentKind.QUEUE) day.segments[i - 1].duration else 0.0
                val hour = Instant.ofEpochSecond(s.start.toLong()).atZone(zone).hour
                val sample = Sample(s.start, hour, wait, day.id)
                all.add(sample)
                total += wait
                liftRides += 1
                s.primaryKey?.let { perLift.getOrPut(it) { mutableListOf() }.add(sample) }
            }
        }
        lifts = perLift.map { LiftStats(it.key, it.value.sortedBy { s -> s.date }) }
            .sortedWith(compareByDescending<LiftStats> { it.average }.thenBy { it.key })
        byHour = average(all)
        ridesByHour = all.groupingBy { it.hour }.eachCount()
    }

    fun stats(key: String) = lifts.firstOrNull { it.key == key }

    /** Die ruhigsten Stunden. Stunden mit weniger als [minRides] Fahrten sagen nichts aus. */
    fun quietestHours(limit: Int = 2, minRides: Int = 3): List<Int> =
        byHour.entries.filter { (ridesByHour[it.key] ?: 0) >= minRides }.sortedWith(compareBy<Map.Entry<Int, Double>> { it.value }.thenBy { it.key })
            .take(limit).map { it.key }.sorted()

    companion object {
        const val BUSY_THRESHOLD = 5 * 60.0
        fun average(samples: List<Sample>): Map<Int, Double> =
            samples.groupBy { it.hour }.mapValues { (_, v) -> v.sumOf { it.wait } / v.size }
    }
}

/** Hilfen zum Abspielen eines Tages. */
object DayTimeline {
    /** Index des letzten Punkts mit Zeitstempel ≤ [time]; vor dem ersten Punkt 0. */
    fun index(time: Time, points: List<TrackPoint>): Int {
        if (points.isEmpty()) return 0
        var lo = 0
        var hi = points.size - 1
        if (time <= points[0].timestamp) return 0
        if (time >= points[hi].timestamp) return hi
        while (lo < hi) {
            val mid = (lo + hi + 1) / 2
            if (points[mid].timestamp <= time) lo = mid else hi = mid - 1
        }
        return lo
    }

    /** Der Abschnitt, in dem ein Punkt liegt. */
    fun segment(index: Int, segments: List<Segment>): Segment? {
        var lo = 0
        var hi = segments.size - 1
        while (lo <= hi) {
            val mid = (lo + hi) / 2
            val s = segments[mid]
            when {
                index < s.startIndex -> hi = mid - 1
                index > s.endIndex -> lo = mid + 1
                else -> return s
            }
        }
        return null
    }
}
