package com.greg.skitracker.core.coach

import com.greg.skitracker.core.analysis.Turn
import com.greg.skitracker.core.analysis.TurnReport
import com.greg.skitracker.core.band.BandSignals
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.serialization.Serializable
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** Ein Schwung im Video. Zeiten in Sekunden ab Beginn des Videos. */
@Serializable
data class RideTurn(
    val number: Int,
    val start: Double,
    val end: Double,
    val left: Boolean,
    val speedIn: Double,
    val speedOut: Double,
    /** Kurvenlage, Grad. */
    val lean: Double,
    val radius: Double,
    val uncertain: Boolean = false,
    /** Größte Verdrehung Oberkörper gegen Bein, Grad (nur mit Band). */
    val twist: Double? = null,
)

/** Messpunkt für Datenleiste und Kurve: Zeit im Video, Tempo km/h, Kurvenlage Grad (positiv = links). */
@Serializable
data class RidePoint(val t: Double, val speed: Double, val lean: Double? = null)

/** Was der Tracker zu einem Clip weiß, in Videozeit. */
@Serializable
data class RideData(
    val turns: List<RideTurn> = emptyList(),
    val points: List<RidePoint> = emptyList(),
    /** Wo die Kamera steht, aus Sicht des Fahrers, z. B. „Bei 0 s: Kamera 60 m entfernt, vor dem Fahrer“. */
    val camera: List<String> = emptyList(),
    /** So viel früher als das Bein dreht der Oberkörper, s (nur mit Band). */
    val upperBodyLead: Double? = null,
    /** Schwünge gemessen (Profil Technik oder Maximal); sonst nur Tempo aus dem GPS. */
    val hasTurns: Boolean = false,
    val hasBand: Boolean = false,
) {
    fun turnAt(t: Double): RideTurn? = turns.firstOrNull { t >= it.start && t < it.end }

    fun pointAt(t: Double): RidePoint? = points.minByOrNull { abs(it.t - t) }?.takeIf { abs(it.t - t) <= 1.5 }

    /** Text der Datenleiste im Video. */
    fun bar(t: Double): String {
        val parts = arrayListOf(String.format(Locale.GERMANY, "%.1f s", t))
        turnAt(t)?.let { parts += "Schwung ${it.number} ${if (it.left) "links" else "rechts"}" }
        pointAt(t)?.let { p ->
            parts += "${p.speed.roundToInt()} km/h"
            p.lean?.let { parts += "Lage ${abs(it).roundToInt()}°" }
        }
        return parts.joinToString("  |  ")
    }

    /** Tabelle für das KI-Modell, eine Zeile je Schwung. [toeRight]: Rechtskurve = Zehenkante (Regular); null = Ski. */
    fun table(toeRight: Boolean?): String = buildString {
        append("Schwung,Start_s,Ende_s,Seite")
        if (toeRight != null) append(",Kante")
        append(",Tempo_rein_kmh,Tempo_raus_kmh,Kurvenlage_max_Grad,Radius_m")
        if (hasBand) append(",Oberkoerper_gegen_Bein_Grad")
        append(",Messung")
        for (t in turns) {
            append("\n${t.number},${one(t.start)},${one(t.end)},${if (t.left) "links" else "rechts"}")
            if (toeRight != null) append(if (t.left != toeRight) ",Zehen" else ",Fersen")
            append(",${t.speedIn.roundToInt()},${t.speedOut.roundToInt()},${t.lean.roundToInt()},${t.radius.roundToInt()}")
            if (hasBand) append(",${t.twist?.roundToInt() ?: "unbekannt"}")
            append(if (t.uncertain) ",unsicher" else ",gut")
        }
    }

    companion object {
        private fun one(v: Double) = String.format(Locale.ROOT, "%.1f", v)

        /** Aus der fusionierten Abfahrt. [clipStart] = Beginn des Videos auf der Uhr des Fahrer-Handys. */
        fun from(run: FusedRun, report: TurnReport, clipStart: Time, duration: Double, camera: GeoPoint?, band: BandSignals? = null, upperBodyLead: Double? = null): RideData {
            val shift = run.startDate - clipStart
            val turns = report.turns.filter { visible(it, shift, duration) }.mapIndexed { i, t ->
                RideTurn(
                    i + 1, t.start + shift, t.end + shift, t.direction == Turn.Direction.LEFT, t.speedIn * 3.6, t.speedOut * 3.6, t.peakLean, t.radius, t.uncertain,
                    band?.let { twist(it, run.startDate + t.start, run.startDate + t.end) },
                )
            }
            val points = ArrayList<RidePoint>()
            var last = Double.NEGATIVE_INFINITY
            for ((i, s) in run.samples.withIndex()) {
                val t = s.t + shift
                if (t < -1 || t > duration + 1 || t - last < 0.09) continue
                last = t
                points += RidePoint(t, s.horizontalSpeed * 3.6, report.leanTrack.getOrNull(i))
            }
            val path = run.samples.filter { it.t + shift in -2.0..duration + 2 }
                .map { s -> run.coordinate(s).let { Triple(s.t + shift, GeoPoint(it.latitude, it.longitude), Math.toDegrees(Math.atan2(s.vEast, s.vNorth))) } }
            return RideData(turns, points, cameraNotes(path, duration, camera), upperBodyLead, hasTurns = true, hasBand = band != null)
        }

        /** Ohne Bewegungssensoren: nur das Tempo der Trackpunkte. */
        fun from(track: List<TrackPoint>, clipStart: Time, duration: Double, camera: GeoPoint?): RideData {
            val near = track.filter { it.timestamp - clipStart in -3.0..duration + 3 }
            val path = near.zipWithNext { a, b -> Triple(a.timestamp - clipStart, a.coordinate, GeoMath.bearing(a.coordinate, b.coordinate)) }
            return RideData(points = near.map { RidePoint(it.timestamp - clipStart, it.speed * 3.6) }, camera = cameraNotes(path, duration, camera))
        }

        private fun visible(t: Turn, shift: Double, duration: Double) = minOf(t.end + shift, duration) - maxOf(t.start + shift, 0.0) >= 0.3

        private fun twist(s: BandSignals, from: Time, to: Time): Double? {
            val a = ((from - s.start) * s.rate).toInt().coerceIn(0, s.size)
            val b = ((to - s.start) * s.rate).toInt().coerceIn(a, s.size)
            val known = (a until b).filter { !s.twist[it].isNaN() }
            return if (known.size < (b - a) / 2 || known.isEmpty()) null else known.maxOf { abs(s.twist[it]) }.toDouble()
        }

        private fun cameraNotes(path: List<Triple<Double, GeoPoint, Double>>, duration: Double, camera: GeoPoint?): List<String> {
            if (camera == null || path.isEmpty()) return emptyList()
            return listOf(0.0, duration / 2, duration).mapNotNull { at ->
                val (t, place, heading) = path.minBy { abs(it.first - at) }
                if (abs(t - at) > 2) return@mapNotNull null
                val meters = GeoMath.distance(place, camera)
                // Näher ist die Richtung wegen der GPS-Genauigkeit Zufall
                if (meters < 12) return@mapNotNull "Bei ${at.roundToInt()} s: Kamera ganz nah am Fahrer"
                val angle = ((GeoMath.bearing(place, camera) - heading) % 360 + 540) % 360 - 180
                val side = when {
                    abs(angle) <= 45 -> "vor dem Fahrer"
                    abs(angle) >= 135 -> "hinter dem Fahrer"
                    angle > 0 -> "rechts vom Fahrer"
                    else -> "links vom Fahrer"
                }
                "Bei ${at.roundToInt()} s: Kamera etwa ${(meters / 5).roundToInt() * 5} m entfernt, $side"
            }
        }
    }
}

/** Zu welcher Abfahrt ein Clip gehört. */
object ClipMatching {
    /** Index der Fahrt, die sich am längsten mit dem Clip überschneidet (mindestens 2 s oder der halbe Clip). */
    fun best(runs: List<Pair<Time, Time>>, clipStart: Time, duration: Double): Int? {
        fun overlap(r: Pair<Time, Time>) = minOf(r.second, clipStart + duration) - maxOf(r.first, clipStart)
        return runs.indices.maxByOrNull { overlap(runs[it]) }?.takeIf { overlap(runs[it]) >= minOf(2.0, duration / 2) }
    }
}
