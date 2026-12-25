package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath

/**
 * Wie weit es im Lift noch bis zur Station ist (wie `LiftProgress.swift`, iOS 4.20). Gerechnet aus dem eigenen Fortschritt auf
 * der Trasse, nicht aus der Fahrzeit laut Plan: So stimmt es auch, wenn der Lift langsamer läuft.
 */
class LiftProgress(lifts: List<Lift>, val tuning: Tuning = Tuning.standard) {
    data class Status(
        /** `Lift.groupKey` */
        val key: String,
        /** Anteil der Strecke bis zur Station, 0–1. */
        val fraction: Double,
        /** Strecke bis zur Station, m. */
        val distance: Double,
        /** Zeit bis zur Station beim Tempo der letzten Minute, s. */
        val remaining: Double,
        /** Die Bahn fährt danach weiter (Sektion I einer Bahn mit zwei Sektionen). */
        val endsAtMiddleStation: Boolean,
    )

    data class Tuning(
        val maxOffset: Double = 40.0,
        /** Tempo über diesen Zeitraum, s. */
        val window: Double = 90.0,
        val minWindow: Double = 20.0,
        /** So weit streut der Ort beim Anstehen, m. Die Fahrt beginnt beim letzten Punkt darunter. */
        val startMargin: Double = 20.0,
        /** So weit muss man in der Zeit gekommen sein, m. */
        val minProgress: Double = 40.0,
        /** Langsamer steht der Lift, m/s. Dann lässt sich nichts vorhersagen. */
        val minSpeed: Double = 0.8,
        /** Sektionen einer Bahn schließen so nah aneinander an, m. */
        val sectionGap: Double = 200.0,
        /** Bei ungenaueren Orten (m) darf man um den Unterschied weiter weg sein, höchstens um den zweiten Wert, m. */
        val goodAccuracy: Double = 15.0,
        val maxExtraOffset: Double = 30.0,
        /** Liegt die ganze Liftfahrt im Mittel weiter von einer Bahn weg, m, ist es die daneben. */
        val maxRideOffset: Double = 60.0,
        /** So schnell muss man mindestens sein, solange die Erkennung die Fahrt noch für Gehen hält, m/s. */
        val minBoardingSpeed: Double = 1.8,
        /** Weiter weg zählt beim Vergleich zweier Trassen nicht schlechter, m. */
        val maxComparedOffset: Double = 100.0,
    ) {
        companion object { val standard = Tuning() }
    }

    private val lines: List<Pair<LiftLine, Boolean>> = lifts.mapNotNull { lift ->
        val line = LiftLine.of(lift) ?: return@mapNotNull null
        val end = lift.line.lastOrNull() ?: return@mapNotNull null
        val continues = lifts.any { other ->
            val start = other.line.firstOrNull(); val top = other.line.lastOrNull()
            other.id != lift.id && other.groupKey == lift.groupKey && start != null && top != null &&
                GeoMath.distance(start, end) <= tuning.sectionGap && GeoMath.distance(top, end) > tuning.sectionGap
        }
        line to continues
    }

    /** Stand während der Aufzeichnung. [segments]: Abschnitte dieser Punkte bis jetzt. Kurz nach dem Einsteigen gilt die Fahrt dort noch als Gehen. */
    fun status(points: List<TrackPoint>, segments: List<Segment>): Status? {
        val current = segments.lastOrNull() ?: return null
        val walking = current.kind == SegmentKind.WALK
        if (current.kind != SegmentKind.LIFT && !walking || current.startIndex >= points.size) return null
        return status(points.takeLast(200), points.subList(current.startIndex, points.size), if (walking) tuning.minBoardingSpeed else tuning.minSpeed)
    }

    /**
     * Stand beim letzten Punkt; null, wenn man an keiner Trasse entlang nach oben fährt. [ride]: die ganze Fahrt bis jetzt. Laufen zwei
     * Bahnen nebeneinander (A1 und A3 ab der Mittelstation), entscheidet sie, mit welcher man unten eingestiegen ist.
     */
    fun status(points: List<TrackPoint>, ride: List<TrackPoint> = emptyList(), minSpeed: Double = tuning.minSpeed): Status? {
        val last = points.lastOrNull() ?: return null
        var from = points.size
        while (from > 0 && last.timestamp - points[from - 1].timestamp <= tuning.window) from--
        val recent = points.subList(from, points.size)
        val first = recent.firstOrNull() ?: return null
        if (last.timestamp - first.timestamp < tuning.minWindow) return null
        val found = mutableListOf<Pair<Double, Status>>()
        for ((line, middle) in lines) {
            val now = line.position(last.coordinate) ?: continue
            if (now.first > limit(last)) continue
            // Ab dem ersten Punkt an der Trasse, sonst zählt der Weg zum Lift mit
            val on = recent.mapNotNull { p -> line.position(p.coordinate)?.takeIf { it.first <= limit(p) }?.let { Triple(p.timestamp, it.first, it.second) } }
            // und erst ab dem Losfahren, sonst zählt das Anstehen mit
            val lowest = on.minOfOrNull { it.third } ?: continue
            val start = on.lastOrNull { it.third <= lowest + tuning.startMargin } ?: continue
            val time = last.timestamp - start.first
            val progress = now.second - start.third
            if (time < tuning.minWindow || progress < tuning.minProgress || progress / time < minSpeed) continue
            val offset = on.sumOf { it.second } / on.size
            val left = maxOf(line.length - now.second, 0.0)
            found += offset to Status(line.key, minOf(now.second / line.length, 1.0), left, left / (progress / time), middle)
        }
        if (ride.isEmpty()) return found.minByOrNull { it.first }?.second
        val whole = found.map { it.second.key }.distinct().associateWith { meanOffset(ride, it) }
        return found.filter { whole.getValue(it.second.key) <= tuning.maxRideOffset }
            .minWithOrNull(compareBy({ whole.getValue(it.second.key) }, { it.first }))?.second
    }

    private fun limit(p: TrackPoint) = tuning.maxOffset + (p.horizontalAccuracy - tuning.goodAccuracy).coerceIn(0.0, tuning.maxExtraOffset)

    /** Mittlerer Abstand der Fahrt zu allen Sektionen dieser Bahn, m. Höchstens rund 60 Punkte genügen. */
    private fun meanOffset(ride: List<TrackPoint>, key: String): Double {
        val own = lines.map { it.first }.filter { it.key == key }
        return (ride.indices step maxOf(1, ride.size / 60)).map { i ->
            minOf(own.mapNotNull { it.position(ride[i].coordinate)?.first }.minOrNull() ?: Double.POSITIVE_INFINITY, tuning.maxComparedOffset)
        }.average()
    }
}
