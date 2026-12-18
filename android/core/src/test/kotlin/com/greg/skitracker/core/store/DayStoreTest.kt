package com.greg.skitracker.core.store

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.replay.ReplaySensorSource
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.TrackPointCodec
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DayStoreTest {
    private fun tempDir() = Files.createTempDirectory("daystore").toFile()

    private fun analyzer() = DayAnalyzer(resortFor = { pts ->
        val mid = pts[pts.size / 2].coordinate
        Fixtures.ischgl.takeIf { it.manifest.contains(mid) }
    })

    @Test
    fun appendFinishAndReload() {
        val dir = tempDir()
        val store = DayStore(dir)
        val (engine, points) = Fixtures.track("ischgl_synthetic_day.skireplay")
        var day = store.startDay(points.first().timestamp)
        day = store.append(points.take(1000), engine, day)
        assertTrue(store.activeDay() != null)
        assertNotNull(store.engine(day))
        day = store.finish(day, engine, points.drop(1000), now = points.last().timestamp)
        assertFalse(day.isActive)
        assertNull(store.engine(day))
        assertEquals(TrackPointCodec.decode(TrackPointCodec.encode(points)), store.points(day))

        // Neu laden: gleiche Daten von der Platte
        val reloaded = DayStore(dir)
        val d = reloaded.day(day.id)!!
        assertEquals(day, d)
        assertEquals(points.size, reloaded.points(d).size)
        val expected = Fixtures.replay("ischgl_synthetic_day.skireplay").header.expected!!
        val summary = DaySummary(reloaded.segments(d))
        assertEquals(expected.runs, summary.runs.size)
        assertEquals(expected.lifts, summary.lifts.size)
        assertEquals(expected.runs, d.runCount)

        reloaded.delete(d)
        assertTrue(reloaded.allDays().isEmpty())
        assertTrue(DayStore(dir).allDays().isEmpty())
    }

    @Test
    fun backupRoundTripBetweenStores() {
        val a = DayStore(tempDir(), analyzer())
        val (engine, points) = Fixtures.track("ischgl_real_day.skireplay")
        val day = a.finish(a.startDay(points.first().timestamp, mode = TrackingMode.SKI), engine, points, points.last().timestamp)
        val text = a.exportBackup("0.2 (Build 2)", now = 1_766_000_000.0).encode()

        val b = DayStore(tempDir(), analyzer())
        assertEquals(1, b.importBackup(BackupFile.decode(text)))
        assertEquals(0, b.importBackup(BackupFile.decode(text)))   // doppelt: übersprungen
        val imported = b.day(day.id)!!
        assertEquals(day.runCount, imported.runCount)
        assertEquals(day.liftCount, imported.liftCount)
        assertEquals("ischgl", imported.resortID)
        assertEquals(a.points(day), b.points(imported))
    }

    @Test
    fun sessionRecordsReplayLikeTheEngine() = runBlocking {
        val store = DayStore(tempDir())
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val file = "ischgl_hard_day.skireplay"
        val log = Fixtures.replay(file)
        var clock = log.header.startDate
        val session = TrackingSession(store, scope, { listOf(ReplaySensorSource(log, speed = 0.0)) }, now = { clock })
        val done = CompletableDeferred<Unit>()
        session.onStopped = { done.complete(Unit) }
        session.start()
        withTimeout(60_000) { done.await() }
        clock += 1
        scope.cancel()

        val day = store.allDays().single()
        assertFalse(day.isActive)
        val (engine, points) = Fixtures.track(file)
        assertEquals(points.size, store.points(day).size)
        assertEquals(engine.metrics.distance, day.distance, 1e-6)
        val summary = DaySummary(store.segments(day))
        assertEquals(log.header.expected!!.runs, summary.runs.size)
        assertEquals(log.header.expected!!.lifts, summary.lifts.size)
        assertEquals(TrackingSession.State.IDLE, session.live.value.state)
    }
}

class SeasonTotalsTest {
    @Test
    fun totalsSkipWalkingDays() {
        val store = DayStore(java.nio.file.Files.createTempDirectory("season").toFile(), DayAnalyzer(resortFor = { Fixtures.ischgl }))
        val (engine, points) = Fixtures.track("ischgl_real_day.skireplay")
        store.finish(store.startDay(points.first().timestamp), engine, points, points.last().timestamp)
        val (e2, p2) = Fixtures.track("ischgl_synthetic_day.skireplay")
        store.finish(store.startDay(p2.first().timestamp, mode = TrackingMode.WALKING_TEST), e2, p2, p2.last().timestamp)
        val t = SeasonTotals.compute(store, Fixtures.ischgl)
        assertEquals(1, t.days)
        assertTrue(t.runs > 0)
        assertTrue(t.collection!!.drivenCount > 0)
        assertNotNull(t.records.entry(com.greg.skitracker.core.analysis.RecordBook.Entry.Kind.TOP_SPEED))
    }
}
