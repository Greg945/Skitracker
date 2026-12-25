package com.greg.skitracker.core.crew

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.matching.ElementMatch
import com.greg.skitracker.core.replay.ReplaySensorSource
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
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
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** „Wie war die Piste?“ gleich nach der Abfahrt: wann gefragt wird und nach welchen Pisten (wie `RatingPromptTests.swift`). */
class RatingPromptTest {
    private val t0 = 1_800_000_000.0

    private fun segment(kind: SegmentKind, from: Double, to: Double, descent: Double = 0.0, endIndex: Int = 1) =
        Segment(kind = kind, start = t0 + from, end = t0 + to, startIndex = 0, endIndex = endIndex, distance = 1000.0, descent = descent, maxSpeed = 10.0)

    private fun match(key: String?, distance: Double) = ElementMatch(key = key, elementID = null, startIndex = 0, endIndex = 1, distance = distance)

    @Test
    fun asksOnceTheRunIsReallyOver() {
        val run = segment(SegmentKind.RUN, 0.0, 200.0, 300.0)
        assertNull(RatingPrompt.finishedRun(listOf(run)))
        assertEquals(0, RatingPrompt.finishedRun(listOf(run, segment(SegmentKind.QUEUE, 200.0, 230.0))))
        assertEquals(0, RatingPrompt.finishedRun(listOf(run, segment(SegmentKind.LIFT, 200.0, 260.0))))
        // Kurz auf die anderen warten ist kein Ende, die Hütte schon.
        assertNull(RatingPrompt.finishedRun(listOf(run, segment(SegmentKind.PAUSE, 200.0, 290.0))))
        assertEquals(0, RatingPrompt.finishedRun(listOf(run, segment(SegmentKind.PAUSE, 200.0, 420.0))))
        assertNull(RatingPrompt.finishedRun(listOf(segment(SegmentKind.RUN, 0.0, 20.0, 12.0), segment(SegmentKind.LIFT, 20.0, 90.0))))
        assertNull(RatingPrompt.finishedRun(listOf(segment(SegmentKind.LIFT, 0.0, 300.0))))
    }

    @Test
    fun onlyNumberedPistesWithoutStarsAndEnoughDistance() {
        val matches = listOf(match("piste:12", 900.0), match(null, 400.0), match("piste:13", 1500.0), match("piste:8", 100.0), match("way:9", 2000.0))
        val numbered = setOf("piste:12", "piste:13", "piste:8", "piste:1")
        assertEquals(listOf("piste:13", "piste:12"), RatingPrompt.pistes(matches, numbered, emptySet()))
        assertEquals(listOf("piste:12"), RatingPrompt.pistes(matches, numbered, setOf("piste:13")))
        assertEquals(listOf("piste:8"), RatingPrompt.pistes(listOf(match("piste:8", 150.0)), numbered, emptySet()))   // kurz, aber alles
    }

    /** Ein ganzer Tag aus dem Replay: nach jeder Abfahrt höchstens eine Frage, Bewertetes nicht noch einmal. */
    @Test
    fun aWholeDayAsksOncePerRun() = runBlocking {
        val log = Fixtures.replay("ischgl_real_day.skireplay")
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val session = TrackingSession(DayStore(Files.createTempDirectory("prompt").toFile()), scope,
            { listOf(ReplaySensorSource(log, speed = 0.0)) }, now = { log.header.startDate })
        val rated = mutableSetOf<String>()
        val asked = mutableListOf<String>()
        var withdrawn = 0
        val prompt = RatingPromptService(now = { log.header.startDate })
        prompt.rated = { rated.toSet() }
        prompt.notify = { key, _ -> asked += key; rated += key }
        prompt.withdraw = { withdrawn++ }
        session.onRunFinished = { segments, points -> prompt.runFinished(segments, points, 0.0, Fixtures.ischgl) }
        val done = CompletableDeferred<Unit>()
        session.onStopped = { done.complete(Unit) }
        session.onDayFinished = { prompt.reset() }
        session.start()
        withTimeout(60_000) { done.await() }
        scope.cancel()
        assertTrue(asked.isNotEmpty() && asked.size <= 5, "$asked")
        assertEquals(asked.toSet().size, asked.size)
        assertTrue(asked.first() == "piste:13" || asked.first() == "piste:12", "$asked")
        assertNull(prompt.current.value)   // Tag vorbei
        assertTrue(withdrawn > 0)
    }

    @Test
    fun theQuestionExpires() {
        val resort = Fixtures.ischgl
        val line = assertNotNull(resort.pisteForGroup("piste:13")).line
        var now = t0
        var saved = true
        val notified = mutableListOf<Pair<String, Boolean>>()
        var withdrawn = 0
        val rated = mutableSetOf<String>()
        val prompt = RatingPromptService(saveReminds = { saved = it }, now = { now })
        prompt.rated = { rated }
        prompt.notify = { key, followUp -> notified += key to followUp }
        prompt.withdraw = { withdrawn++ }
        val points = line.mapIndexed { i, p -> TrackPoint(timestamp = t0 + i * 3, coordinate = p, altitude = 2700.0 - i, speed = 10.0, horizontalAccuracy = 5.0) }
        val end = points.size * 3.0
        val segments = listOf(segment(SegmentKind.RUN, 0.0, end, 300.0, points.size - 1), segment(SegmentKind.LIFT, end, end + 60))
        fun ask() { prompt.reset(); prompt.runFinished(segments, points, 300.0, resort) }

        ask()
        assertEquals("piste:13", prompt.current.value?.keys?.first())
        assertEquals("piste:13", prompt.nextKey)
        assertEquals(listOf("piste:13" to false), notified.toList())
        prompt.runFinished(segments, points, 300.0, resort)   // dieselbe Abfahrt noch einmal
        assertEquals(1, notified.size)
        prompt.update(310.0)
        assertNotNull(prompt.current.value)
        prompt.update(340.0)   // wieder unterwegs
        assertNull(prompt.current.value)

        ask()
        now += 31 * 60
        prompt.update(300.0)
        assertNull(prompt.current.value)

        // Alles bewertet: Die Mitteilung geht weg, die Sterne auf der Tafel bleiben.
        ask()
        rated += prompt.current.value!!.keys
        val before = withdrawn
        prompt.ratingsChanged()
        assertEquals(before + 1, withdrawn)
        assertNotNull(prompt.current.value)
        assertNull(prompt.nextKey)
        rated.clear()

        prompt.setReminds(false)
        notified.clear()
        ask()
        assertNotNull(prompt.current.value)   // auf der Tafel ja, sonst nirgends
        assertNull(prompt.nextKey)
        assertTrue(notified.isEmpty())
        assertEquals(false, saved)
    }
}
