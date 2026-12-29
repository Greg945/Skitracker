package com.greg.skitracker.core.store

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.replay.ReplaySensorSource
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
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

    /** Unlesbare Punkte: Der Tag wird gemeldet statt leer angelegt, ein guter Stand lässt sich danach noch einspielen (iOS 4.40). */
    /** Auch an einem gewöhnlichen Tag: Der Tag zeigt die Summe seiner Abfahrten, das Schieben zum Lift zählt nicht (iOS 4.75). */
    @Test
    fun dayDescentIsTheSumOfItsRuns() {
        val store = DayStore(tempDir())
        val day = store.startDay(1_800_000_000.0).copy(isActive = false, descent = 1260.0, ascent = 1300.0)
        store.save(day)
        val segments = listOf(SegmentKind.RUN to 700.0, SegmentKind.WALK to 60.0, SegmentKind.RUN to 500.0).mapIndexed { i, (kind, descent) ->
            Segment(kind, day.startDate + i * 600, day.startDate + (i + 1) * 600, i, i, descent = descent)
        }
        val stored = store.store(DayAnalyzer.Result(segments), day)
        assertEquals(1200.0, stored.descent)
        assertEquals(1300.0, stored.ascent)
    }

    @Test
    fun unreadableBackupDayDoesNotBlockAGoodOne() {
        val a = DayStore(tempDir(), analyzer())
        val (engine, points) = Fixtures.track("ischgl_real_day.skireplay")
        a.finish(a.startDay(points.first().timestamp), engine, points, points.last().timestamp)
        val good = a.exportBackup("test", now = 1_766_000_000.0)
        val broken = good.copy(days = good.days.map { it.copy(points = emptyList()) })   // so liefert der Leser unbekannte Formate

        val b = DayStore(tempDir(), analyzer())
        assertEquals(0, b.importBackup(broken))
        assertEquals(1, b.unreadableDays.size)
        assertTrue(b.allDays().isEmpty())
        assertEquals(1, b.importBackup(good))
        assertTrue(b.unreadableDays.isEmpty())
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

    /** Das Band am Handgelenk braucht frische Werte, obwohl die App im Hintergrund nichts veröffentlicht. */
    @Test
    fun bandValuesAreFreshInTheBackground() = runBlocking<Unit> {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val log = Fixtures.replay("ischgl_hard_day.skireplay")
        val fed = CompletableDeferred<Unit>()
        val source = object : com.greg.skitracker.core.sensors.SensorSource {
            override val name = "Test"
            override val isAvailable = true
            override fun events() = kotlinx.coroutines.flow.flow {
                for (e in log.entries) emit(e.event)
                fed.complete(Unit)
                kotlinx.coroutines.awaitCancellation()
            }
        }
        var clock = log.header.startDate + log.duration
        val session = TrackingSession(DayStore(tempDir()), scope, { listOf(source) }, now = { clock })
        session.isUIVisible = false
        assertNull(session.bandValues())
        session.start()
        withTimeout(60_000) {
            fed.await()
            // Zwischen Quelle und Sitzung liegt ein Puffer
            while (session.latestLocation()?.first?.timestamp != log.entries.last { it.event is com.greg.skitracker.core.sensors.SensorEvent.Location }.event.timestamp) kotlinx.coroutines.delay(10)
        }
        clock += TrackingSession.BAND_DETECTION_INTERVAL
        val v = assertNotNull(session.bandValues(live = false))
        scope.cancel()
        assertEquals(log.header.expected!!.runs, v.runs)
        assertTrue(v.topSpeed > 5 && v.distance > 1_000 && v.descent > 100)
        assertNotNull(v.run)
    }

    /** Gondel ins Tal und Heimfahrt im Auto sind kein Skifahren; zweimal speichern ändert nichts mehr (wie iOS 4.16). */
    @Test
    fun dayTotalsCountOnlySkiing() {
        val store = DayStore(tempDir())
        val start = 1_800_000_000.0
        var day = store.startDay(start).copy(isActive = false, distance = 30_000.0, ascent = 1_150.0, descent = 1_700.0, maxSpeed = 25.0)
        store.save(day)
        fun part(kind: com.greg.skitracker.core.domain.SegmentKind, i: Int, distance: Double, ascent: Double, descent: Double, top: Double) =
            com.greg.skitracker.core.tracking.Segment(kind, start + i * 600, start + (i + 1) * 600, i, i, distance, ascent, descent, top, 2000.0, 2000.0)
                val segments = listOf(part(com.greg.skitracker.core.domain.SegmentKind.LIFT, 0, 3_000.0, 1_000.0, 0.0, 6.0), part(com.greg.skitracker.core.domain.SegmentKind.RUN, 1, 4_000.0, 0.0, 700.0, 18.0),
            part(com.greg.skitracker.core.domain.SegmentKind.LIFT, 2, 3_000.0, 0.0, 900.0, 6.0), part(com.greg.skitracker.core.domain.SegmentKind.OTHER, 3, 20_000.0, 150.0, 100.0, 25.0))
        repeat(2) {
            day = store.store(DayAnalyzer.Result(segments), day)
            assertEquals(700.0, day.descent)
            assertEquals(1_000.0, day.ascent)
            assertEquals(10_000.0, day.distance)
            assertEquals(18.0, day.maxSpeed)
            assertEquals(1, day.runCount); assertEquals(2, day.liftCount)
        }
    }

    @Test
    fun outdatedDaysAreEvaluatedAgainOnce() {
        val store = DayStore(tempDir(), analyzer())
        val (engine, points) = Fixtures.track("ischgl_synthetic_day.skireplay")
        val day = store.finish(store.startDay(points.first().timestamp), engine, points.take(400), points[399].timestamp)
        assertEquals(0, store.refreshOutdatedDays())
        store.save(day.copy(segmentsVersion = DayAnalyzer.VERSION - 1))
        assertEquals(1, store.refreshOutdatedDays())
        kotlin.test.assertNotNull(store.storedSegments(store.day(day.id)!!))
        assertEquals(0, store.refreshOutdatedDays())
    }

    /** Scheitert der Start, bleibt kein leerer Skitag zurück; ohne Standort beginnt keiner (wie iOS 4.22). */
    @Test
    fun aFailedStartLeavesNoEmptyDay() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val store = DayStore(tempDir())
            val broken = TrackingSession(store, scope, { throw java.io.IOException("kein GPS") })
            broken.start()
            assertEquals(TrackingSession.State.IDLE, broken.live.value.state)
            assertNotNull(broken.live.value.errorMessage)
            assertTrue(store.allDays().isEmpty())

            val blocked = TrackingSession(store, scope, { emptyList() })
            blocked.startBlocker = { "Standort fehlt" }
            blocked.start()
            assertEquals(TrackingSession.State.IDLE, blocked.live.value.state)
            assertTrue(store.allDays().isEmpty())
        } finally { scope.cancel() }
    }
    /** Gestern war der Akku leer: Heute beginnt kein Anhängsel an den alten Tag, und seine Werte bleiben (iOS 4.29/4.30). */
    @Test
    fun yesterdaysOpenDayIsClosedInsteadOfResumed() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val store = DayStore(tempDir())
            val now = System.currentTimeMillis() / 1000.0
            val yesterday = now - 26 * 3600
            var day = store.startDay(yesterday)
            val engine = com.greg.skitracker.core.tracking.TrackingEngine()
            for (i in 0 until 40) engine.process(com.greg.skitracker.core.sensors.SensorEvent.Location(com.greg.skitracker.core.sensors.LocationReading(
                yesterday + i, com.greg.skitracker.core.domain.GeoPoint(46.98 + i * 1e-4, 10.32), 2300.0, 5.0, 5.0, 11.0, 0.5)))
            day = store.append(engine.drainPoints(), engine, day)
            val distance = day.distance
            assertTrue(distance > 100)
            val empty = store.startDay(yesterday)

            val session = TrackingSession(store, scope, { emptyList() }, now = { now })
            session.restoreIfNeeded()
            assertEquals(TrackingSession.State.IDLE, session.live.value.state)
            val closed = store.day(day.id)!!
            assertTrue(!closed.isActive && closed.pointCount == 40 && closed.distance == distance)
            assertTrue(kotlin.math.abs(closed.endDate!! - (yesterday + 39)) < 1)
            kotlin.test.assertNull(store.day(empty.id))
        } finally { scope.cancel() }
    }

    @Test
    fun warnsOnlyWhenStorageIsLow() {
        kotlin.test.assertNull(StorageSpace.warning(null))
        kotlin.test.assertNull(StorageSpace.warning(5_000_000_000))
        assertTrue(StorageSpace.warning(250_000_000)!!.contains("Schaff vor dem Skitag"))
        assertTrue(StorageSpace.warning(50_000_000)!!.contains("nicht mitgeschrieben"))
    }

    /** Startet die App neu, während jemand liegt, bleibt der Hinweis offen, aber nur am selben Tag (iOS 4.49). */
    @Test
    fun openFallSurvivesARestart() = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val raised = System.currentTimeMillis() / 1000.0 - 300
            val alert = com.greg.skitracker.core.safety.FallDetector.Alert(raised - 45, com.greg.skitracker.core.domain.GeoPoint(46.98, 10.32), 14.0)
            var saved: String? = null
            fun json(day: String) = kotlinx.serialization.json.Json.encodeToString(com.greg.skitracker.core.safety.FallDetector.OpenAlert.serializer(),
                com.greg.skitracker.core.safety.FallDetector.OpenAlert(day, alert, raised))
            fun session(store: DayStore) = TrackingSession(store, scope, { emptyList() }).also { s -> s.saveOpenFall = { saved = it }; s.loadOpenFall = { saved } }

            val store = DayStore(tempDir())
            saved = json(store.startDay(raised - 60).id)
            val s = session(store)
            s.restoreIfNeeded()
            assertEquals(alert, s.live.value.fallAlert)
            assertEquals(alert.time, s.unansweredFall())   // die 90 s zum Antworten sind längst um
            s.dismissFall()
            kotlin.test.assertNull(saved)
            s.stop()

            val other = DayStore(tempDir())
            saved = json("ein anderer Tag")
            other.startDay(raised - 60)
            val o = session(other)
            o.restoreIfNeeded()
            kotlin.test.assertNull(o.live.value.fallAlert)
            o.stop()
        } finally { scope.cancel() }
    }

    @Test
    fun openDayIsOnlyOverOnAnotherDay() {
        val zone = java.time.ZoneId.of("Europe/Vienna")
        fun at(d: Int, h: Int) = java.time.ZonedDateTime.of(2027, 1, d, h, 0, 0, 0, zone).toEpochSecond().toDouble()
        assertTrue(!TrackingSession.isOver(at(5, 9), at(5, 15), zone))
        assertTrue(!TrackingSession.isOver(at(5, 23), at(6, 0), zone))
        assertTrue(TrackingSession.isOver(at(5, 16), at(6, 9), zone))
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
