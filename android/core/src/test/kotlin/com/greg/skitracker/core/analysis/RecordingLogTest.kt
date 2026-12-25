package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.log.RecordingLog
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals

class RecordingLogTest {
    @Test fun logLinesRoundTrip() {
        val log = RecordingLog(Files.createTempDirectory("log").toFile())
        log.add("GPS", "Lücke 20 s\nin Fahrt")
        log.add("TAG", "beendet")
        val lines = RecordingLog.lines(log.files().first().file)
        assertEquals(listOf("GPS", "TAG"), lines.map { it.tag })
        assertEquals("Lücke 20 s in Fahrt", lines.first().text)
    }
}
