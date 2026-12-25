package com.greg.skitracker.core.store

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.GpxImport
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import java.nio.file.Files
import java.time.Instant
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class GpxImportTest {
    private val readings: List<LocationReading> by lazy {
        Fixtures.replay("ischgl_real_day.skireplay").entries.mapNotNull { (it.event as? SensorEvent.Location)?.reading }
    }

    private fun gpx(shift: Double = 0.0, extra: (LocationReading) -> String = { "" }): ByteArray =
        ("<gpx creator=\"Test\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:x=\"http://x\"><trk><trkseg>" + readings.joinToString("") { r ->
            "<trkpt lat=\"${r.coordinate.latitude}\" lon=\"${r.coordinate.longitude}\"><ele>${r.altitude ?: 0.0}</ele>" +
                "<time>${Instant.ofEpochSecond((r.timestamp + shift).toLong())}</time>${extra(r)}</trkpt>"
        } + "</trkseg></trk></gpx>").toByteArray()

    @Test
    fun speedCountsOnlyWhenItFitsThePositions() {
        val meters = GpxImport.read(gpx { "<extensions><x:speed>${it.speed ?: 0.0}</x:speed></extensions>" })
        val kilometers = GpxImport.read(gpx { "<extensions><x:gps speed=\"${(it.speed ?: 0.0) * 3.6}\"/></extensions>" })
        val nonsense = GpxImport.read(gpx { "<x:speed>99</x:speed>" })
        val fast = readings.indices.maxBy { readings[it].speed ?: 0.0 }
        assertTrue(abs((meters.readings[fast].speed ?: 0.0) - readings[fast].speed!!) < 0.01)
        assertTrue(abs((kilometers.readings[fast].speed ?: 0.0) - readings[fast].speed!!) < 0.01)
        assertTrue(nonsense.readings.all { it.speed == null && it.speedAccuracy == null })
        assertEquals("Test", meters.creator)
    }

    @Test
    fun unusableFilesSayWhy() {
        fun problem(text: String) = (runCatching { GpxImport.read(text.toByteArray()) }.exceptionOrNull() as? GpxImport.ImportException)?.problem
        assertEquals(GpxImport.Problem.UNREADABLE, problem("kein xml"))
        assertEquals(GpxImport.Problem.UNREADABLE, problem("<html></html>"))
        assertEquals(GpxImport.Problem.NO_TIMES, problem("<gpx><trkpt lat=\"47\" lon=\"10\"><ele>1</ele></trkpt></gpx>"))
        assertEquals(GpxImport.Problem.NO_ALTITUDES, problem("<gpx><trkpt lat=\"47\" lon=\"10\"><time>2026-01-02T10:00:00Z</time></trkpt></gpx>"))
    }

    /** Zwei Tage in zwei Dateien; dieselbe Datei noch einmal ändert nichts. */
    @Test
    fun importsEachDayOnce() {
        val store = DayStore(Files.createTempDirectory("gpx").toFile())
        val service = GpxImportService(store)
        fun file(name: String, data: ByteArray) = GpxImportService.Source(name) { data }
        val outcome = service.importFiles(listOf(file("a.gpx", gpx()), file("b.gpx", gpx(-86_400.0)), file("c.gpx", "x".toByteArray())))
        assertEquals(listOf(2, 0, 1), listOf(outcome.imported, outcome.known, outcome.failed.size))
        assertTrue(store.allDays().size == 2 && store.allDays().all { !it.isActive && it.runCount == 5 }, "${store.allDays().map { it.runCount }}")
        val again = service.importFiles(listOf(file("a.gpx", gpx())))
        assertEquals(0 to 1, again.imported to again.known)
        assertEquals("1 Tag war schon da.", again.text)
        assertEquals(2, store.allDays().size)
    }
}
