package com.greg.skitracker.core.backup

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.replay.ReplayEncoder
import com.greg.skitracker.core.replay.ReplayParser
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class BackupTest {
    @Test
    fun roundTripKeepsPoints() {
        val (engine, points) = Fixtures.track("ischgl_hard_day.skireplay")
        val m = engine.metrics
        val file = BackupFile(
            1, 1_768_700_000.0, "0.1 (Build 1)",
            listOf(
                BackupFile.Day(
                    "6F9619FF-8B86-D011-B42D-00C04FC964FF", points.first().timestamp, points.last().timestamp, "ischgl",
                    null, m.distance, m.movingTime, m.maxSpeed, m.ascent, m.descent, m.maxAltitude, m.minAltitude,
                    points.size, null, points,
                ),
            ),
        )
        val text = file.encode()
        // iOS-Datumsformat: ganze Sekunden
        assertTrue(text.contains("\"exportedAt\":\"2026-01-18T01:33:20Z\""))
        assertFalse(text.contains("\"note\""))
        val back = BackupFile.decode(text)
        assertEquals(points.size, back.days[0].points.size)
        assertEquals(points[10].coordinate, back.days[0].points[10].coordinate)
        assertEquals(points[10].timestamp, back.days[0].points[10].timestamp, 1e-6)
    }

    /** Ein Backup, wie es iOS schreibt (Schlüssel sortiert, "/" escaped, ohne Bruchteile). */
    @Test
    fun readsIOSStyleBackup() {
        val ios = """{"appVersion":"2.0 (Build 8)","days":[{"ascent":10,"descent":20,"distance":1000,"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","maxSpeed":12.5,"movingTime":600,"pointCount":0,"points":"AQ==","resortID":"ischgl","startDate":"2026-01-17T08:30:00Z"}],"exportedAt":"2026-01-18T10:00:00Z","version":1}"""
        val f = BackupFile.decode(ios)
        assertEquals(1, f.days.size)
        assertEquals(ReplayParser.parseIso("2026-01-17T08:30:00Z"), f.days[0].startDate)
        assertEquals(0, f.days[0].points.size)
    }

    @Test
    fun replayEncoderRoundTrip() {
        val log = Fixtures.replay("ischgl_technique_demo.skireplay")
        val enc = ReplayEncoder(log.header.startDate)
        val text = (listOf(enc.headerLine("test", "android")) + log.entries.take(500).map { enc.line(it.event) }).joinToString("\n")
        val back = ReplayParser.parse(text)
        assertEquals(500, back.entries.size)
        assertEquals(log.entries[42].event, back.entries[42].event)
    }
}
