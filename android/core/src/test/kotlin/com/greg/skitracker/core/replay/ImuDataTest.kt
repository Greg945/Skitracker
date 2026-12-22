package com.greg.skitracker.core.replay

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuBatcher
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.ImuSample
import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.sensors.QuaternionConvention
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.Vector3
import kotlin.math.abs
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** IMU-Rohdaten: Bündeln, `.skimotion`-Format, Replay mit Begleitdatei (wie `ImuDataTests.swift`). */
class ImuDataTest {
    private fun sample(t: Double, k: Double = 0.0) =
        ImuSample(t, Vector3(k, -1.0, 0.5), Vector3(0.1, k, -0.2), Quaternion(0.1, 0.2, 0.3, sqrt(1 - 0.14)))

    private val start = 1_778_307_200.0

    @Test
    fun batcherDeliversOnePacketPerSecond() {
        for (rate in listOf(25.0, 50.0, 100.0)) {
            val batcher = ImuBatcher()
            val batches = ArrayList<ImuBatch>()
            for (i in 0 until (rate * 10).toInt()) {
                val t = 100 + i / rate
                batcher.add(sample(t), start + t - 100, t)?.let { batches += it }
            }
            assertTrue(batches.size in 9..10, "$rate Hz: ${batches.size}")
            for (b in batches) {
                assertTrue(abs(b.samples.size - rate) <= 1)
                assertTrue(abs(b.date(b.samples.last()) - b.timestamp) < 1e-9)
            }
        }
    }

    @Test
    fun codecRoundTripKeepsAnchorsAndValues() {
        val out = java.io.ByteArrayOutputStream()
        out.write(ImuFileCodec.encodeHeader(ImuFileCodec.Header(sampleRate = 50.0, startDate = start)))
        val batches = (0 until 3).map { k ->
            ImuBatch(start + k + 0.987654, 5000 + k + 0.99, (0 until 50).map { sample(5000 + k + it / 50.0, it.toDouble()) })
        }
        for (b in batches) out.write(ImuFileCodec.encodeBlock(b))
        val data = out.toByteArray()
        val (header, decoded) = ImuFileCodec.decode(data)
        assertEquals(50.0, header.sampleRate)
        assertTrue(abs(header.startDate - start) < 1e-6)
        assertEquals(3, decoded.size)
        for ((a, b) in batches.zip(decoded)) {
            assertTrue(abs(a.timestamp - b.timestamp) < 1e-6)
            assertEquals(a.anchorUptime, b.anchorUptime)
            assertEquals(a.samples.size, b.samples.size)
            for ((x, y) in a.samples.zip(b.samples)) {
                assertTrue(abs(x.uptime - y.uptime) < 1e-4)
                assertTrue(abs(x.f.x - y.f.x) < 1e-5 && abs(x.w.y - y.w.y) < 1e-5 && abs(x.q.w - y.q.w) < 1e-6)
            }
        }
        assertTrue(ImuFileCodec.batches(data, start + 1.5, start + 1.6).isNotEmpty())
        assertEquals(2, ImuFileCodec.decode(data.copyOf(data.size - 30)).second.size)
        assertEquals(44, ImuFileCodec.BYTES_PER_SAMPLE)
    }

    @Test
    fun notAnImuFileIsRejected() {
        assertFailsWith<Exception> { ImuFileCodec.decode("hello world, nothing".toByteArray()) }
    }

    /** Mitgelieferte Fusion-Demo: 100 Hz, Pakete pro Sekunde, Sekunden-Werte aus den Rohdaten. */
    @Test
    fun fusionDemoReplayHasImuAndMotion() {
        val log = Fixtures.replay("ischgl_fusion_demo.skireplay")
        val batches = log.entries.mapNotNull { (it.event as? SensorEvent.Imu)?.batch }
        assertTrue(batches.size in 145..151, "${batches.size} Pakete")
        val samples = batches.flatMap { it.samples }
        assertTrue(samples.size > 14_000)
        val span = samples.last().uptime - samples.first().uptime
        assertTrue(abs((samples.size - 1) / span - 100) < 1)
        val motion = log.entries.mapNotNull { (it.event as? SensorEvent.Motion)?.reading }
        assertTrue(motion.size >= 140)
        assertTrue(motion.any { abs(it.yawRate ?: 0.0) > 0.2 })
        assertEquals(QuaternionConvention.DEVICE_TO_REFERENCE, QuaternionConvention.detect(samples.take(6000)))
        val g = QuaternionConvention.DEVICE_TO_REFERENCE.gravity(samples[100].q)
        assertTrue(g.y < -0.9)
        assertTrue((samples[100].f - g).length < 0.05)
    }
}
