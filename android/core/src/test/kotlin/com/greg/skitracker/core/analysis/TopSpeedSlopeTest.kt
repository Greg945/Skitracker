package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class TopSpeedSlopeTest {
    private val start = GeoPoint(46.98, 10.32)

    /** Gleichmäßiges Gefälle nach Osten. */
    private fun plane(slope: Double) = ElevationModel { lat, lon -> 2500 - slope * GeoMath.distance(GeoPoint(lat, start.longitude), GeoPoint(lat, lon)) }

    private fun run(speed: Double, count: Int = 21): Pair<Segment, List<TrackPoint>> {
        val points = (0 until count).map { TrackPoint(it.toDouble(), GeoMath.destination(start, 90.0, it * speed), 2500.0, speed, 5.0) }
        return Segment(kind = SegmentKind.RUN, start = 0.0, end = count - 1.0, startIndex = 0, endIndex = count - 1, maxSpeed = speed) to points
    }

    @Test
    fun fasterAlongTheSlope() {
        val (segment, points) = run(20.0)
        val slope = assertNotNull(TopSpeedSlope.of(segment, points, plane(0.4)))
        assertEquals(40.0, slope.gradient, 1.0)
        assertEquals(1.077, slope.speed / 20, 0.003)
    }

    @Test
    fun nothingWithoutAUsableSlope() {
        val (segment, points) = run(20.0)
        assertNull(TopSpeedSlope.of(segment, points, plane(1.5)))
        // Zu kurz, um ein Gefälle zu messen
        val (short, few) = run(2.0, 5)
        assertNull(TopSpeedSlope.of(short, few, plane(0.4)))
        // Abschnitt passt nicht zu den Punkten
        assertNull(TopSpeedSlope.of(segment, points.take(5), plane(0.4)))
    }
}
