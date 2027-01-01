package com.greg.skitracker.core.crew

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.serialization.json.Json
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Wie `PisteTimeTests.swift`. */
class PisteTimeTest {
    private val course = PisteTime.Course(Fixtures.ischgl)
    private val key = "piste:11"
    private val line = PisteProfile.all(Fixtures.ischgl.pistes.filter { it.groupKey == key }, null, PisteProfile.Tuning(maxProfiles = 1)).first().samples

    /** Fahrt entlang der Piste von [from] bis [to] (Anteile), [speed] m/s je Anteil. */
    private fun ride(from: Double = 0.0, to: Double = 1.0, speed: (Double) -> Double): List<TrackPoint> {
        var t = 1_800_000_000.0
        val total = line.last().distance
        return line.filter { it.distance / total in from..to }.map { s ->
            val v = speed(s.distance / total)
            TrackPoint(t, GeoPoint(s.coordinate.latitude, s.coordinate.longitude), s.altitude, v, 5.0).also { t += 20 / v }
        }
    }

    private fun time(from: Double = 0.0, to: Double = 1.0, speed: (Double) -> Double) = assertNotNull(course.time(key, ride(from, to, speed)))

    @Test fun measuresBetweenTheStations() {
        val t = time { 10.0 }
        assertEquals(0, t.first); assertEquals(10, t.splits.size)
        assertTrue(abs(t.seconds - t.length * 0.9 / 10) < 3, "${t.seconds} bei ${t.length} m")
        assertEquals(36, t.topSpeed)
    }

    @Test fun comparesOnlyTheCommonStretch() {
        val d = assertNotNull(time(from = 0.2) { 10.0 }.duel(time(to = 0.9) { 8.0 }))
        assertTrue(abs(d.gap - d.length * (1 / 10.0 - 1 / 8.0)) < 3, "${d.gap}")
        assertTrue(abs(d.mine - d.length / 10) < 3)
    }

    @Test fun saysWhereTimeWasLost() {
        val d = assertNotNull(time { if (it > 0.7) 6.0 else 12.0 }.duel(time { 12.0 }))
        assertEquals(PisteTime.Part.BOTTOM, d.worst?.key)
        assertNull(d.best)
        assertEquals(d.gap, d.parts.values.sum(), 0.05)
    }

    @Test fun ignoresShortPartsAndOtherLines() {
        assertNull(course.time(key, ride(to = 0.5) { 10.0 }))
        assertNull(time { 10.0 }.duel(time { 9.0 }.copy(length = 10)))
        assertNull(course.time("piste:gibtsnicht", ride { 10.0 }))
    }

    @Test fun keepsTheBetterRide() {
        val slow = time { 8.0 }; val fast = time { 11.0 }
        assertEquals(fast, PisteTime.merge(listOf(mapOf(key to slow), mapOf(key to fast), mapOf(key to slow)))[key])
    }

    @Test fun survivesTheWayToFriends() {
        val book = RatingBook(times = mapOf(key to time { 10.0 }))
        assertEquals(book, assertNotNull(book.shared(0.0)).let { RatingBook.fromJson(Json.parseToJsonElement(it.toJson().toString())) })
        // Kaputte Einträge reißen die anderen nicht mit.
        val broken = """{"times":{"a":{"i":0,"l":900,"s":[0,5,3],"t":1,"v":3},"b":{"i":8,"l":900,"s":[0,5,9]},"c":{"i":0,"l":900,"s":[0,50],"t":1,"v":30}}}"""
        assertEquals(setOf("c"), RatingBook.fromJson(Json.parseToJsonElement(broken)).times.keys)
        assertTrue("times" !in RatingBook().toJson())
    }

    @Test fun dropsTimesBeforeComments() {
        val note = PisteRating.of(5, note = "x".repeat(100), at = 1.0)
        val many = (1..150).associate { "piste:$it" to note }
        val t = time { 10.0 }
        val shared = assertNotNull(RatingBook(many, times = (1..150).associate { "piste:$it" to t.copy(t = it.toLong()) }).shared(0.0))
        assertEquals(many, shared.ratings)
        assertTrue(shared.times.size in 1..149 && "piste:150" in shared.times)
        assertTrue(shared.toJson().toString().length <= RatingBook.MAX_BYTES)
    }

    @Test fun demoFriendHasTimes() {
        val times = DemoFriend.times(course, 1_800_000_000.0)
        assertTrue(times.size >= 8, "${times.keys}")
        for ((k, t) in times) assertEquals(t, RatingBook.fromJson(RatingBook(times = mapOf(k to t)).toJson()).times[k])
    }
}
