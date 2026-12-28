package com.greg.skitracker.core.band

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BandStreamTest {
    private fun hex(sensor: Int, counter: Long, time: Long) = "%02x%016x%016x".format(sensor, counter, time) + "0100"

    private fun json(sensor: Int = 33, counter: Long = 5, time: Long = 1000, xyz: String = "[1,-2,4096,3,4,-32768]") =
        """{"type":"data","sensor":$sensor,"t_band":$time,"t_phone":1100,"xyz":$xyz,"hex":"${hex(sensor, counter, time)}"}"""

    @Test
    fun parsesPacketsAndCounter() {
        val p = assertIs<BandMessage.Data>(BandStreamParser.parse(json(), 1105)).packet
        assertEquals(33, p.sensor); assertEquals(1000, p.bandTime); assertEquals(1100, p.phoneTime); assertEquals(1105, p.appTime)
        assertEquals(5, p.counter); assertEquals(2, p.count)
        assertContentEquals(shortArrayOf(1, -2, 4096, 3, 4, -32768), p.values)
        // Kopf passt nicht zur Zeile: Zähler nicht erfinden
        assertNull(BandStreamParser.counter(hex(34, 5, 1000), 33, 1000))
        assertNull(BandStreamParser.counter("0100", 33, 1000))
    }

    @Test
    fun toleratesEverythingElse() {
        assertIs<BandMessage.Unreadable>(BandStreamParser.parse(json(xyz = "null"), 0))
        assertIs<BandMessage.Unreadable>(BandStreamParser.parse(json(xyz = "[1,2]"), 0))
        assertIs<BandMessage.Unreadable>(BandStreamParser.parse(json(xyz = "[1,2,99999]"), 0))
        assertIs<BandMessage.Ping>(BandStreamParser.parse("""{"type":"ping"}""", 0))
        assertIs<BandMessage.Info>(BandStreamParser.parse("""{"type":"info","text":"hallo"}""", 0))
        assertNull(BandStreamParser.parse("kaputt", 0))
        assertTrue(!BandSensor.isValid(Short.MIN_VALUE, Short.MIN_VALUE, 5))
        assertTrue(BandSensor.isValid(Short.MIN_VALUE, 1, 5))
    }

    @Test
    fun fileRoundTripSkipsATornLastLine() {
        val file = File.createTempFile("band", ".skiband")
        val w = BandFileWriter(file)
        w.event(7, "verbunden, neu")
        w.packet(BandPacket(33, 1, 2, 3, null, shortArrayOf(1, 2, 3)))
        w.packet(BandPacket(34, 4, 5, 6, 9, shortArrayOf(-1, -2, -3)))
        w.close()
        file.appendText("33,1,2,3,4,5")
        val events = ArrayList<BandFile.Event>(); val packets = ArrayList<BandPacket>()
        BandFile.read(file, { events += it }) { packets += it }
        assertEquals(listOf(BandFile.Event(7, "verbunden, neu")), events)
        assertEquals(listOf(null, 9L), packets.map { it.counter })
        assertContentEquals(shortArrayOf(-1, -2, -3), packets[1].values)
        file.delete()
    }

    private fun waitFor(what: String, seconds: Int = 10, condition: () -> Boolean) {
        val end = System.currentTimeMillis() + seconds * 1000
        while (!condition()) { check(System.currentTimeMillis() < end) { "Zeit abgelaufen: $what" }; Thread.sleep(10) }
    }

    @Test
    fun linkRecordsReconnectsAndStops() {
        val server = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
        val clients = java.util.concurrent.atomic.AtomicInteger()
        thread(isDaemon = true) {
            runCatching {
                while (true) {
                    val s = server.accept()
                    val n = clients.incrementAndGet()
                    thread(isDaemon = true) {
                        runCatching {
                            val out = s.getOutputStream()
                            // Der erste Kunde wird nach 20 Paketen getrennt, der zweite bekommt laufend Daten.
                            var i = 0L
                            while (n > 1 || i < 20) { out.write((json(counter = i, time = 1000 + i * 100) + "\n").toByteArray()); out.flush(); i++; Thread.sleep(10) }
                        }
                        s.close()
                    }
                }
            }
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val link = BandLink(scope, port = server.localPort, retryDelay = 50)
        val file = File.createTempFile("link", ".skiband")
        link.startRecording(file)
        waitFor("zweite Verbindung") { link.status.value.recordedPackets >= 40 }
        assertEquals(1, link.status.value.drops)
        waitFor("Rate") { link.status.value.accelerationRate > 50 }
        assertEquals(BandLink.Phase.STREAMING, link.status.value.phase)
        link.stopRecording()
        assertEquals(BandLink.Phase.OFF, link.status.value.phase)
        assertNull(link.currentFile)
        val events = ArrayList<String>(); var packets = 0
        BandFile.read(file, { events += it.text }) { packets++ }
        assertEquals(listOf("verbunden", "getrennt", "verbunden"), events)
        assertTrue(packets >= 40)
        Thread.sleep(200)
        assertEquals(BandLink.Phase.OFF, link.status.value.phase)
        assertEquals(2, clients.get())
        scope.cancel(); server.close(); file.delete()
    }

    @Test
    fun linkWaitsForAServerThatIsNotThere() {
        val port = ServerSocket(0).use { it.localPort }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val link = BandLink(scope, port = port, retryDelay = 50)
        link.setWatching(true)
        waitFor("kein Server") { link.status.value.phase == BandLink.Phase.NO_SERVER }
        link.setWatching(false)
        assertEquals(BandLink.Phase.OFF, link.status.value.phase)
        assertNotNull(link.status.value)
        scope.cancel()
    }
}
