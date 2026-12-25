package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Wie steil es an der schnellsten Stelle einer Abfahrt war, und das Tempo entlang des Hangs (wie `TopSpeedSlope.swift`).
 *
 * Annahme: Das GPS meldet das waagrechte Tempo. Auf dem Hang ist man dann um 1/cos der Neigung schneller, bei 40 % Gefälle 8 %.
 * „Spitze“ bleibt überall der gemessene Wert, damit Tage vergleichbar bleiben. Das Gefälle kommt aus dem Geländemodell: Die
 * GPS-Höhe schwankt zu stark.
 */
data class TopSpeedSlope(
    /** Gefälle in Fahrtrichtung, Prozent; negativ = bergauf. */
    val gradient: Double,
    /** Geschätztes Tempo entlang des Hangs, m/s. */
    val speed: Double,
) {
    companion object {
        /** Halbe Messlänge um die schnellste Stelle, m. */
        private const val HALF_LENGTH = 30.0
        /** Mehr ist ein Fehler im Gelände oder im Ort, Prozent. */
        private const val MAX_GRADIENT = 100.0

        fun of(run: Segment, points: List<TrackPoint>, terrain: ElevationModel): TopSpeedSlope? {
            if (run.kind != SegmentKind.RUN || run.startIndex < 0 || run.startIndex > run.endIndex || run.endIndex >= points.size) return null
            val range = run.startIndex..run.endIndex
            val top = SpeedHeatmap.indexOfTopSpeed(run.maxSpeed, points.subList(run.startIndex, run.endIndex + 1)) ?: return null
            fun walk(step: Int): Pair<Int, Double> {
                var i = run.startIndex + top
                var way = 0.0
                while (way < HALF_LENGTH && i + step in range) {
                    way += GeoMath.distance(points[i].coordinate, points[i + step].coordinate)
                    i += step
                }
                return i to way
            }
            val (a, before) = walk(-1)
            val (b, after) = walk(1)
            val way = before + after
            if (way < HALF_LENGTH) return null
            val high = points[a].coordinate.let { terrain.elevation(it.latitude, it.longitude) } ?: return null
            val low = points[b].coordinate.let { terrain.elevation(it.latitude, it.longitude) } ?: return null
            val slope = (high - low) / way
            if (abs(slope) * 100 > MAX_GRADIENT) return null
            return TopSpeedSlope(slope * 100, run.maxSpeed * sqrt(1 + slope * slope))
        }
    }
}
