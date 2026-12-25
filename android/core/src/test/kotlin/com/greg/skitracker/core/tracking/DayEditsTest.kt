package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.store.DayStore
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DayEditsTest {
    private val start = 1_797_940_800.0
    private fun points(n: Int, speed: (Int) -> Double = { 8.0 }, lat: (Int) -> Double = { 46.98 + it * 1e-6 }) = (0 until n).map { i ->
        TrackPoint(start + i, GeoPoint(lat(i), 10.31), 2500 - i * 0.1, speed(i), 5.0)
    }

    @Test fun trimAndKindsApply() {
        val e = DayEdits(trimStart = start + 10, trimEnd = start + 20)
        assertEquals(11, e.trim(points(100)).size)
        val seg = Segment(SegmentKind.LIFT, start, start + 100, 0, 100)
        val k = DayEdits().setKind(SegmentKind.RUN, start + 10, start + 90)
        assertEquals(SegmentKind.RUN, k.apply(listOf(seg)).single().kind)
        // Weniger als die Hälfte überlappt: bleibt
        val small = DayEdits().setKind(SegmentKind.RUN, start + 10, start + 40)
        assertEquals(SegmentKind.LIFT, small.apply(listOf(seg)).single().kind)
        // Eine neue Änderung am selben Stück ersetzt die alte
        assertEquals(1, k.setKind(SegmentKind.PAUSE, start + 20, start + 80).kinds.size)
    }

    @Test fun drivingHomeIsSuggestedAsEnd() {
        // 300 s im Gebiet, danach 200 s schnell hinaus
        val pts = points(500, speed = { if (it < 300) 5.0 else 15.0 })
        val segs = listOf(Segment(SegmentKind.RUN, start + 100, start + 250, 100, 250))
        val end = DayEdits.suggestedEnd(pts, segs) { pts.indexOfFirst { p -> p.coordinate == it } < 300 }
        assertEquals(start + 250, end)
        assertNull(DayEdits.suggestedEnd(pts, segs) { true })
    }

    @Test fun storeKeepsPointsAndBackupCarriesEdits() {
        val dir = Files.createTempDirectory("edits").toFile()
        try {
            val store = DayStore(dir)
            val pts = points(6000)
            val engine = TrackingEngine()
            var day = store.startDay(start)
            day = store.append(pts, engine, day)
            day = store.finish(day, engine, emptyList(), start + 6000)
            day = store.setEdits(DayEdits(trimEnd = start + 3000), day)
            assertTrue(day.edits!!.isTrimmed)
            assertNotNull(day.edits!!.original)
            assertEquals(3001, store.points(day).size)
            // Neu öffnen: Korrektur gespeichert, Punkte vollständig
            val again = DayStore(dir)
            val d2 = again.day(day.id)!!
            assertTrue(d2.edits!!.isTrimmed)
            assertEquals(6000, again.storedPoints(d2).size)
            // Backup hin und zurück
            val text = again.exportBackup("t", start).encode()
            assertTrue("\"trimEnd\":\"2026-12-22" in text || "\"trimEnd\"" in text)
            val back = BackupFile.decode(text).days.single().edits!!
            assertEquals(start + 3000, back.trimEnd)
            // Zurücknehmen stellt die alten Werte her
            val undone = again.setEdits(DayEdits(), d2)
            assertNull(undone.edits)
            assertEquals(6000, again.points(undone).size)
        } finally {
            dir.deleteRecursively()
        }
    }
}

class LockScreenPaceTest {
    private val pace = LockScreenPace()
    private fun v(speed: Int, activity: String = "run", max: Int = 60) = LockScreenPace.Value(speed, max, activity == "run", activity)

    @Test fun onTheRunEveryVisibleChangeCounts() {
        assertTrue(pace.shouldUpdate(null, v(40), 0.0))
        assertTrue(pace.shouldUpdate(v(40), v(44), 3.0))
        assertTrue(!pace.shouldUpdate(v(40), v(41), 3.0))
        assertTrue(!pace.shouldUpdate(v(40), v(60), 1.0))
        assertTrue(pace.shouldUpdate(v(1), v(0), 3.0))
    }

    @Test fun liftAndPauseAreQuiet() {
        assertTrue(!pace.shouldUpdate(v(18, "lift"), v(21, "lift"), 3.0))
        assertTrue(pace.shouldUpdate(v(18, "lift"), v(21, "lift"), 21.0))
        assertTrue(!pace.shouldUpdate(v(0, "pause"), v(0, "pause"), 30.0))
        assertTrue(pace.shouldUpdate(v(0, "pause"), v(0, "pause"), 45.0))
        assertTrue(pace.shouldUpdate(v(18, "lift"), v(18, "run"), 3.0))
        assertTrue(pace.shouldUpdate(v(60, max = 60), v(61, max = 61), 3.0))
    }

    @Test fun aLiftRideCostsFewUpdates() {
        var last: LockScreenPace.Value? = null; var since = 0.0; var count = 0
        for (i in 0 until 160) {
            val value = v(17 + i % 4, "lift")
            if (pace.shouldUpdate(last, value, since)) { last = value; since = 0.0; count++ }
            since += 3
        }
        assertTrue(count <= 24)
    }
}

/** „Neu berechnen“ in „Tag korrigieren“ (wie die iOS-Tests seit 4.5). */
class DayRecalculationTest {
    private fun recordedDay(): Pair<DayStore, com.greg.skitracker.core.store.DayRecord> {
        val store = DayStore(Files.createTempDirectory("recalc").toFile())
        // Fixtures.track nimmt den Schalter nicht: das Replay mit Barometer an aufzeichnen
        val (engine, points) = com.greg.skitracker.core.Fixtures.track("ischgl_real_day.skireplay")
        return store to store.finish(store.startDay(points.first().timestamp), engine, points, points.last().timestamp)
    }

    @Test fun recalculatingWithoutBarometerIsReversibleAndInTheBackup() {
        val (store, day) = recordedDay()
        org.junit.Assume.assumeTrue(store.points(day).any { it.altitudeSource == AltitudeSource.BAROMETER })
        val edited = store.setEdits(DayEdits(gpsAltitudeOnly = true), day)
        assertTrue(store.points(edited).all { it.altitudeSource == AltitudeSource.GPS })
        assertTrue(store.storedPoints(edited).any { it.altitudeSource == AltitudeSource.BAROMETER })   // Aufzeichnung unverändert
        assertTrue(edited.descent != day.descent && kotlin.math.abs(edited.descent - day.descent) < 0.2 * day.descent)
        assertEquals(day.distance, edited.distance)
        assertEquals(day.maxSpeed, edited.maxSpeed)
        assertEquals(day.runCount, edited.runCount)

        val text = store.exportBackup("test", now = 1_766_000_000.0).encode()
        val other = DayStore(Files.createTempDirectory("recalc2").toFile())
        assertEquals(1, other.importBackup(BackupFile.decode(text)))
        val copy = other.allDays().first()
        assertTrue(copy.edits!!.usesGpsAltitudeOnly)
        assertEquals(edited.descent, copy.descent, 0.01)
        assertTrue(other.points(copy).all { it.altitudeSource == AltitudeSource.GPS })

        val back = store.setEdits(DayEdits(), edited)
        assertEquals(day.ascent, back.ascent)
        assertEquals(day.descent, back.descent)
        assertNull(back.edits)
    }

    @Test fun dayCanBecomeAWalkingTestAndBack() {
        val (store, day) = recordedDay()
        val walk = store.setEdits(DayEdits(), day, TrackingMode.WALKING_TEST)
        assertEquals(TrackingMode.WALKING_TEST, walk.mode)
        assertEquals(day.distance, walk.distance)
        val ski = store.setEdits(DayEdits(), walk, TrackingMode.SKI)
        assertEquals(TrackingMode.SKI, ski.mode)
        assertEquals(day.runCount, ski.runCount)
        assertEquals(day.liftCount, ski.liftCount)
    }

    @Test fun editsFromOlderBackupsStillDecode() {
        val old = DayEdits.fromJson(kotlinx.serialization.json.buildJsonObject { put("kinds", kotlinx.serialization.json.JsonArray(emptyList())) })
        assertTrue(old.isEmpty && !old.usesGpsAltitudeOnly)
        // Zu wenige GPS-Höhen: Der Tag bleibt, wie er ist
        val p = TrackPoint(1_797_940_800.0, GeoPoint(47.0, 10.0), 2000.0, 5.0, 5.0, altitudeSource = AltitudeSource.BAROMETER)
        assertEquals(listOf(p, p), DayEdits(gpsAltitudeOnly = true).adjust(listOf(p, p)))
    }
}
