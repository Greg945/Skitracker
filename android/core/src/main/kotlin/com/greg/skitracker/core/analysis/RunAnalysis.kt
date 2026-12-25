package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Feste Farbskala für Geschwindigkeiten (Hex), gleiche Werte wie iOS. */
object SpeedScale {
    data class Stop(val kmh: Double, val hex: String)
    data class Rgb(val r: Double, val g: Double, val b: Double)

    val stops = listOf(
        Stop(0.0, "#3b5bdb"), // blau: Stehen, Ziehweg
        Stop(20.0, "#15aabf"),
        Stop(35.0, "#40c057"),
        Stop(50.0, "#fab005"),
        Stop(65.0, "#fd7e14"),
        Stop(80.0, "#e03131"), // rot: sehr schnell
    )

    val maxKmh: Double get() = stops.last().kmh

    /** Farbe (RGB 0…1) für eine Geschwindigkeit in m/s. */
    fun rgb(speed: Double): Rgb {
        val kmh = min(max(speed * 3.6, 0.0), maxKmh)
        if (kmh >= maxKmh) return rgbHex(stops.last().hex)
        val hi = stops.indexOfFirst { it.kmh >= kmh }
        if (hi <= 0) return rgbHex(stops[0].hex)
        val a = stops[hi - 1]
        val b = stops[hi]
        val f = (kmh - a.kmh) / (b.kmh - a.kmh)
        val ca = rgbHex(a.hex)
        val cb = rgbHex(b.hex)
        return Rgb(ca.r + (cb.r - ca.r) * f, ca.g + (cb.g - ca.g) * f, ca.b + (cb.b - ca.b) * f)
    }

    fun rgbHex(hex: String): Rgb {
        val v = hex.drop(1).toLongOrNull(16) ?: 0
        return Rgb(((v shr 16) and 0xff) / 255.0, ((v shr 8) and 0xff) / 255.0, (v and 0xff) / 255.0)
    }

    /** ARGB-Int für Compose/Android. */
    fun argb(speed: Double): Int {
        val c = rgb(speed)
        return (0xFF shl 24) or ((c.r * 255).roundToInt() shl 16) or ((c.g * 255).roundToInt() shl 8) or (c.b * 255).roundToInt()
    }

    fun hex(speed: Double): String = "#%06x".format(argb(speed) and 0xFFFFFF)
}

/** Zerlegt eine Abfahrt in Stücke ähnlicher Geschwindigkeit. */
object SpeedHeatmap {
    data class Piece(val range: IntRange, val speed: Double)

    fun pieces(points: List<TrackPoint>, range: IntRange, binWidth: Double = 3 / 3.6, maxPoints: Int = 20): List<Piece> {
        val r = clamp(range, points.size)
        if (points.size < 2 || r.count() < 2) return emptyList()
        fun bin(i: Int) = Math.round(points[i].speed / binWidth).toInt()
        val out = mutableListOf<Piece>()
        var start = r.first
        var sum = 0.0
        var n = 0
        for (i in r) {
            if (n > 0 && (bin(i) != bin(start) || i - start >= maxPoints)) {
                out.add(Piece(start..i, sum / n))
                start = i; sum = 0.0; n = 0
            }
            sum += points[i].speed; n += 1
        }
        if (r.last > start) {
            out.add(Piece(start..r.last, sum / n))
        } else if (out.isNotEmpty()) {
            val last = out.removeAt(out.size - 1)
            out.add(Piece(last.range.first..r.last, last.speed))
        }
        return out
    }

    /** Index des schnellsten Punkts (über drei Punkte gehalten). */
    fun fastestIndex(points: List<TrackPoint>, range: IntRange): Int? {
        val r = clamp(range, points.size)
        if (points.isEmpty() || r.isEmpty()) return null
        if (r.count() < 3) return r.maxByOrNull { points[it].speed }
        return (r.first + 1..r.last - 1).maxByOrNull { held(points, it) }
    }

    /**
     * Tempo, das um diesen Punkt drei Messungen lang gehalten wurde. Am schnellsten Punkt ist das genau die
     * Höchstgeschwindigkeit der Abfahrt (`Segment.maxSpeed`), damit beide Anzeigen dieselbe Zahl nennen.
     */
    /** Stelle, an der die Höchstgeschwindigkeit des Tages gefahren wurde. Schnellere Punkte zählen nicht: Die hat die
     *  Aufzeichnung als Messfehler verworfen, sonst stünde die Spitze an der falschen Stelle. */
    fun indexOfTopSpeed(top: Double, points: List<TrackPoint>): Int? =
        (1 until points.size - 1).filter { held(points, it) <= top + 0.05 }.maxByOrNull { held(points, it) }

    fun held(p: List<TrackPoint>, i: Int): Double {
        if (i - 1 !in p.indices || i + 1 !in p.indices) return p[i].speed
        return minOf(p[i - 1].speed, p[i].speed, p[i + 1].speed)
    }
}

internal fun clamp(range: IntRange, size: Int): IntRange =
    max(range.first, 0)..min(range.last, max(size - 1, 0))

/** Höhenprofil: Höhe und Tempo über der Strecke, ausgedünnt. */
object ElevationProfile {
    data class Sample(val index: Int, val distance: Double, val altitude: Double, val speed: Double)

    fun samples(points: List<TrackPoint>, range: IntRange, maxSamples: Int = 300): List<Sample> {
        val r = clamp(range, points.size)
        if (points.isEmpty() || r.isEmpty()) return emptyList()
        val all = ArrayList<Sample>(r.count())
        var d = 0.0
        for (i in r) {
            if (i > r.first) d += GeoMath.distance(points[i - 1].coordinate, points[i].coordinate)
            all.add(Sample(i, d, points[i].altitude, points[i].speed))
        }
        if (all.size <= maxSamples) return all
        val step = d / (maxSamples - 1)
        val out = mutableListOf(all[0])
        var next = step
        for (s in all.drop(1)) {
            if (s.distance >= next) {
                out.add(s)
                next = s.distance + step
            }
        }
        if (out.last().index != all.last().index) out.add(all.last())
        return out
    }

    fun nearest(samples: List<Sample>, distance: Double): Sample? = samples.minByOrNull { abs(it.distance - distance) }

    /** Der Punkt des Profils, der einem Trackpunkt am nächsten liegt (Sprung im ausgedünnten Profil). */
    fun nearestToIndex(samples: List<Sample>, index: Int): Sample? = samples.minByOrNull { abs(it.index - index) }
}

/** Was Rekorde, Statistik und Wartezeiten von einem Tag brauchen (ohne Trackpunkte). */
data class DayInput(
    val id: String,
    val date: Double,
    val segments: List<Segment>,
    val maxAltitude: Double?,
    /** Höhenmeter bergab des ganzen Tages, wie sie überall in der App stehen (`DayRecord.descent`); null = Summe der Abfahrten. */
    val descent: Double? = null,
)
