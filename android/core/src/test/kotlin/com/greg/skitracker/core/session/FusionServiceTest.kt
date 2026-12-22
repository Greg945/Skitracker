package com.greg.skitracker.core.session

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.fusion.FusionTuning
import com.greg.skitracker.core.replay.RawDataStore
import com.greg.skitracker.core.sensors.SensorEvent
import java.io.File
import java.nio.file.Files
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Fusion aus Rohdateien (wie `FusionService.fuse` auf iOS) und Aufräumen der Rohdaten. */
class FusionServiceTest {
    @Test
    fun fusesRunFromRawFiles() {
        val replay = Fixtures.file("ischgl_fusion_demo.skireplay")
        val dir = Files.createTempDirectory("raw").toFile()
        replay.copyTo(File(dir, replay.name))
        Fixtures.file("ischgl_fusion_demo.skimotion").copyTo(File(dir, "ischgl_fusion_demo.skimotion"))
        val log = Fixtures.replay(replay.name)
        val gps = log.entries.mapNotNull { (it.event as? SensorEvent.Location)?.reading }
        val start = gps.first().timestamp + 5
        val end = gps.last().timestamp - 5
        val result = FusionService.fuse(listOf(start to end), FusionService.Source.Files(listOf(File(dir, replay.name))), FusionTuning.standard)
        val run = assertNotNull(result.single().third)
        assertTrue(run.samples.size > 10, "samples ${run.samples.size}")
        assertTrue(run.date(run.samples.first()) >= start - 0.05 && run.endDate <= end + 0.05, "${run.date(run.samples.first()) - start} ${run.endDate - end}")
        assertTrue(run.quality.gpsAccepted > 0, "gps")

        // ohne IMU-Datei keine Fusion
        File(dir, "ischgl_fusion_demo.skimotion").delete()
        val none = FusionService.fuse(listOf(start to end), FusionService.Source.Files(listOf(File(dir, replay.name))), FusionTuning.standard)
        assertNull(none.single().third)
        dir.deleteRecursively()
    }

    @Test
    fun rawFileDateAndCleanup() {
        val date = FusionService.dateOfRawFile(File("Rohdaten_2026-12-22_09-15-30.skireplay"))
        val expected = LocalDateTime.of(2026, 12, 22, 9, 15, 30).atZone(ZoneId.systemDefault()).toEpochSecond().toDouble()
        assertEquals(expected, date)
        assertNull(FusionService.dateOfRawFile(File("ischgl_real_day.skireplay")))

        val dir = Files.createTempDirectory("raw").toFile()
        val old = File(dir, "a.skimotion").apply { writeBytes(ByteArray(100)); setLastModified(System.currentTimeMillis() - 20 * 86_400_000L) }
        val fresh = File(dir, "b.skimotion").apply { writeBytes(ByteArray(50)) }
        File(dir, "a.skireplay").writeText("x")
        val store = RawDataStore(dir)
        assertEquals(RawDataStore.Usage(150, 1, 2), store.usage())
        assertEquals(1, store.removeImu(14))
        assertTrue(!old.exists() && fresh.exists())
        assertEquals(0, store.removeAllImu(keeping = setOf(fresh.absoluteFile)))
        assertEquals(1, store.removeAllImu())
        assertEquals(RawDataStore.Usage(0, 1, 0), store.usage())
        dir.deleteRecursively()
    }
}
