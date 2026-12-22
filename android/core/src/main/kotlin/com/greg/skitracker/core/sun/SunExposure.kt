package com.greg.skitracker.core.sun

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.geo.degrees
import java.time.ZoneId
import kotlin.math.atan
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.sin

/** Einstellungen der Sonnen-Berechnung. */
data class SunTuning(
    /** Länge eines Pistenstücks, das als Ganzes in der Sonne oder im Schatten liegt, m. */
    val pieceLength: Double = 60.0,
    /** Eine Piste gilt als sonnig, wenn mindestens dieser Anteil ihrer Länge in der Sonne liegt. */
    val sunnyShare: Double = 0.5,
    /** Zeitraster für die Sonnenzeiten, s. */
    val step: Double = 300.0,
    /** Kürzere Sonnenzeiten fallen weg, kürzere Lücken werden überbrückt, s. */
    val minimumWindow: Double = 600.0,
    /** Raster des feinen Geländes (Skigebiet) und des groben (Berge ringsum), m. */
    val nearCell: Double = 30.0,
    val farCell: Double = 150.0,
    /** So weit reicht der Blick zum Berghorizont, m. */
    val horizonDistance: Double = 25_000.0,
    /** Augenhöhe über dem Schnee, m. */
    val eyeHeight: Double = 2.0,
)

/** Sonne auf einer Piste an einem Tag. */
data class SunDay(
    /** Zeiten, in denen die Piste überwiegend in der Sonne liegt. */
    val windows: List<TimeSpan>,
    /** Anteil der Länge in der Sonne (0…1) im Raster von `step` ab `start`, für den Tagesbalken. */
    val shares: List<Double>,
    val start: Time,
    val step: Double,
) {
    val end: Time get() = start + shares.size * step
    /** Größter Anteil des Tages in der Sonne. */
    val maxShare: Double get() = shares.maxOrNull() ?: 0.0
    val total: Double get() = windows.sumOf { it.duration }

    fun share(at: Time): Double {
        val i = floor((at - start) / step).toInt()
        return shares.getOrNull(i) ?: 0.0
    }

    fun isSunny(at: Time): Boolean = windows.any { it.start <= at && at < it.end }
    /** Nächstes Sonnenfenster nach einem Zeitpunkt. */
    fun next(after: Time): TimeSpan? = windows.firstOrNull { it.start > after }
}

/** Welche Pistenstücke zu einem Zeitpunkt in der Sonne liegen (für Karte und Pistenplan). */
class SunSnapshot(
    val resortID: String,
    val date: Time,
    val sun: SolarPosition,
    /** Zusammenhängende Linien in der Sonne. */
    val lit: List<List<GeoPoint>>,
    /** `groupKey` der Pisten, die überwiegend in der Sonne liegen. */
    val sunnyGroups: Set<String>,
) {
    /** Ort und Zeit bestimmen den Inhalt; die Linien selbst zu vergleichen wäre teuer. */
    override fun equals(other: Any?) = other is SunSnapshot && other.resortID == resortID && other.date == date
    override fun hashCode() = resortID.hashCode() * 31 + date.hashCode()
}

/**
 * Sonne und Bergschatten auf allen Pisten eines Skigebiets (wie `SunExposure.swift`). Beim Aufbau wird für jedes
 * Pistenstück der Berghorizont ringsum aus dem Geländemodell bestimmt (rechenintensiv, im Hintergrund aufrufen);
 * danach ist jede Abfrage nur noch ein Vergleich Sonnenhöhe gegen Horizont. Wolken kennt die Rechnung nicht.
 */
class SunExposure(resort: Resort, terrain: ElevationModel, val tuning: SunTuning = SunTuning()) {
    val resortID: String = resort.id
    private val center = GeoPoint(resort.manifest.center[1], resort.manifest.center[0])
    private val pieces: List<Piece>
    /** Horizonthöhe in Grad, [AZIMUTHS] Werte je Stück. */
    private val horizons: FloatArray
    private val groups: Map<String, Group>

    private class Piece(val line: Int, val points: List<GeoPoint>, val length: Double)
    private class Group(val pieces: MutableList<Int> = mutableListOf(), var length: Double = 0.0)

    init {
        val pieces = ArrayList<Piece>()
        val groups = LinkedHashMap<String, Group>()
        resort.pistes.forEachIndexed { i, p ->
            if (p.isArea || p.line.size < 2) return@forEachIndexed
            for (points in split(p.line, tuning.pieceLength)) {
                val length = GeoMath.length(points)
                val g = groups.getOrPut(p.groupKey) { Group() }
                g.pieces += pieces.size
                g.length += length
                pieces += Piece(i, points, length)
            }
        }
        this.pieces = pieces
        this.groups = groups
        val field = HeightField(pieces.flatMap { it.points }, center, terrain, tuning)
        horizons = FloatArray(pieces.size * AZIMUTHS)
        pieces.forEachIndexed { k, piece -> field.horizon(middle(piece.points), AZIMUTHS).copyInto(horizons, k * AZIMUTHS) }
    }

    // Abfragen

    fun snapshot(at: Time): SunSnapshot {
        val sun = SolarPosition.of(at, center)
        val lit = ArrayList<MutableList<GeoPoint>>()
        var lastLine = -1
        var lastPiece = -2
        for (i in pieces.indices) {
            if (!isLit(i, sun)) continue
            if (pieces[i].line == lastLine && i == lastPiece + 1) lit.last() += pieces[i].points.drop(1)
            else lit += pieces[i].points.toMutableList()
            lastLine = pieces[i].line
            lastPiece = i
        }
        val sunny = groups.filter { share(it.value, sun) >= tuning.sunnyShare }.keys
        return SunSnapshot(resortID, at, sun, lit, sunny.toSet())
    }

    /** Sonnenzeiten einer Piste (alle Abschnitte mit diesem `groupKey`) am Kalendertag von `date`. */
    fun day(group: String, date: Time, zone: ZoneId): SunDay? {
        val g = groups[group] ?: return null
        if (g.length <= 0) return null
        val today = SolarPosition.dayOf(date, zone)
        val count = (today.duration / tuning.step).toInt()
        // Mitte jedes Rasterschritts
        val suns = (0 until count).map { SolarPosition.of(today.start + (it + 0.5) * tuning.step, center) }
        val first = suns.indexOfFirst { it.elevation > 0 }
        val last = suns.indexOfLast { it.elevation > 0 }
        if (first < 0 || last < 0) return SunDay(emptyList(), emptyList(), today.start, tuning.step)
        val shares = suns.subList(first, last + 1).map { share(g, it) }
        val start = today.start + first * tuning.step
        return SunDay(windows(shares, start), shares, start, tuning.step)
    }

    private fun windows(shares: List<Double>, start: Time): List<TimeSpan> {
        val out = ArrayList<TimeSpan>()
        shares.forEachIndexed { i, s ->
            if (s < tuning.sunnyShare) return@forEachIndexed
            val from = start + i * tuning.step
            val to = from + tuning.step
            val last = out.lastOrNull()
            if (last != null && from - last.end < tuning.minimumWindow) out[out.size - 1] = TimeSpan(last.start, to)
            else out += TimeSpan(from, to)
        }
        return out.filter { it.duration >= tuning.minimumWindow }
    }

    private fun share(g: Group, sun: SolarPosition): Double {
        if (sun.elevation <= 0 || g.length <= 0) return 0.0
        return g.pieces.sumOf { if (isLit(it, sun)) pieces[it].length else 0.0 } / g.length
    }

    private fun isLit(piece: Int, sun: SolarPosition): Boolean {
        if (sun.elevation <= 0) return false
        val n = AZIMUTHS
        val a = sun.azimuth / 360 * n
        val i = a.toInt() % n
        val f = a - floor(a)
        val lo = horizons[piece * n + i].toDouble()
        val hi = horizons[piece * n + (i + 1) % n].toDouble()
        return sun.elevation > lo * (1 - f) + hi * f
    }

    companion object {
        /** Richtungen je Stück (alle 5°). */
        private const val AZIMUTHS = 72

        /** Teilt eine Linie in gleich lange Stücke von höchstens `length` Metern; die Stützpunkte bleiben erhalten. */
        fun split(line: List<GeoPoint>, length: Double): List<List<GeoPoint>> {
            val total = GeoMath.length(line)
            if (total <= 0) return emptyList()
            val target = total / ceil(total / length)
            val out = ArrayList<List<GeoPoint>>()
            var current = mutableListOf(line[0])
            var room = target
            for (k in 1 until line.size) {
                val a = line[k - 1]
                val b = line[k]
                val d = GeoMath.distance(a, b)
                if (d <= 0) continue
                var done = 0.0
                while (d - done > room + 0.01) {
                    done += room
                    val cut = interpolate(a, b, done / d)
                    current += cut
                    out += current
                    current = mutableListOf(cut)
                    room = target
                }
                current += b
                room -= d - done
            }
            if (current.size >= 2) out += current
            return out
        }

        private fun middle(points: List<GeoPoint>): GeoPoint {
            var rest = GeoMath.length(points) / 2
            for (k in 1 until points.size) {
                val d = GeoMath.distance(points[k - 1], points[k])
                if (d >= rest && d > 0) return interpolate(points[k - 1], points[k], rest / d)
                rest -= d
            }
            return points.last()
        }

        private fun interpolate(a: GeoPoint, b: GeoPoint, f: Double) =
            GeoPoint(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f)
    }
}

/**
 * Höhenraster in Metern um das Skigebiet: fein bei den Pisten, grob für die Berge ringsum.
 * Einmal aus dem Geländemodell gefüllt, damit die Horizontsuche nur noch Felder liest.
 */
private class HeightField(points: List<GeoPoint>, center: GeoPoint, terrain: ElevationModel, private val tuning: SunTuning) {
    private class Grid(val west: Double, val south: Double, east: Double, north: Double, val cell: Double, height: (Double, Double) -> Double?) {
        val columns = max(2, ((east - west) / cell).toInt() + 2)
        val rows = max(2, ((north - south) / cell).toInt() + 2)
        /** NaN = keine Daten */
        val heights = FloatArray(columns * rows) { Float.NaN }

        init {
            for (r in 0 until rows) for (c in 0 until columns) {
                height(west + c * cell, south + r * cell)?.let { heights[r * columns + c] = it.toFloat() }
            }
        }

        /** Bilinear; NaN außerhalb oder neben Lücken. */
        fun height(east: Double, north: Double): Double {
            val x = (east - west) / cell
            val y = (north - south) / cell
            if (x < 0 || y < 0 || x >= columns - 1 || y >= rows - 1) return Double.NaN
            val c = x.toInt()
            val r = y.toInt()
            val fx = x - c
            val fy = y - r
            val i = r * columns + c
            val bottom = heights[i] * (1 - fx) + heights[i + 1] * fx
            val top = heights[i + columns] * (1 - fx) + heights[i + columns + 1] * fx
            return bottom * (1 - fy) + top * fy
        }
    }

    private val projection = LocalProjection(center)
    private val near: Grid
    private val far: Grid

    init {
        val m = points.map(projection::project)
        val west = m.minOfOrNull { it.east } ?: 0.0
        val east = m.maxOfOrNull { it.east } ?: 0.0
        val south = m.minOfOrNull { it.north } ?: 0.0
        val north = m.maxOfOrNull { it.north } ?: 0.0
        val margin = 1500.0
        val reach = tuning.horizonDistance
        near = Grid(west - margin, south - margin, east + margin, north + margin, tuning.nearCell) { e, n ->
            val p = projection.unproject(e, n)
            terrain.elevation(p.latitude, p.longitude)
        }
        far = Grid(west - reach, south - reach, east + reach, north + reach, tuning.farCell) { e, n ->
            val p = projection.unproject(e, n)
            terrain.coarseElevation(p.latitude, p.longitude)
        }
    }

    /** Horizonthöhe (Grad) in `count` Richtungen, beginnend im Norden, im Uhrzeigersinn. Ohne Geländedaten 0. */
    fun horizon(p: GeoPoint, count: Int): FloatArray {
        val o = projection.project(p)
        var ground = near.height(o.east, o.north)
        if (ground.isNaN()) ground = far.height(o.east, o.north)
        if (ground.isNaN()) return FloatArray(count)
        val eye = ground + tuning.eyeHeight
        return FloatArray(count) { i ->
            val a = i.toDouble() / count * 2 * Math.PI
            val dx = sin(a)
            val dy = cos(a)
            var best = 0.0 // Tangens
            var d = tuning.nearCell
            while (d <= tuning.horizonDistance) {
                val e = o.east + dx * d
                val n = o.north + dy * d
                var h = near.height(e, n)
                if (h.isNaN()) h = far.height(e, n)
                if (!h.isNaN()) {
                    // Erdkrümmung abzüglich Lichtbrechung
                    val drop = d * d / (2 * GeoMath.EARTH_RADIUS_M) * 0.87
                    best = max(best, (h - drop - eye) / d)
                }
                d += max(tuning.nearCell, d * 0.04)
            }
            atan(best).degrees.toFloat()
        }
    }
}
