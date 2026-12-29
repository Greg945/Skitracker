package com.greg.skitracker.core.coach

import kotlinx.serialization.Serializable
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

/** So viel muss man zur Uhr dieses Handys addieren, um die echte Uhrzeit zu bekommen. Zeiten in Sekunden. */
@Serializable
data class ClockOffset(val offset: Double, val uncertainty: Double, val measuredAt: Double)

/**
 * Vergleicht die Handyuhr mit einem Zeitserver (SNTP, RFC 4330). Zwei Handys, die das beide tun, haben dieselbe Uhr,
 * auch wenn sie sich nie direkt sehen.
 */
object ClockSync {
    const val HOST = "time.google.com"
    const val PORT = 123
    const val PACKET_SIZE = 48
    const val SAMPLES = 6
    /** Darüber taugt die Messung nicht, s. */
    const val MAX_ROUND_TRIP = 1.5
    /** Sekunden zwischen 1900 (NTP) und 1970. */
    private const val EPOCH = 2_208_988_800L

    /** Anfrage mit der Sendezeit [now]; der Server schickt sie zurück, daran erkennt man die eigene Antwort. */
    fun request(now: Double): ByteArray = ByteArray(PACKET_SIZE).also { it[0] = 0x23; writeTime(it, 40, now) }

    /** Wertet eine Antwort aus: [sent] und [received] sind Zeiten dieses Handys. null = unbrauchbar. */
    fun evaluate(request: ByteArray, reply: ByteArray, sent: Double, received: Double): ClockOffset? {
        if (reply.size < PACKET_SIZE || reply[0].toInt() and 7 != 4) return null
        if ((reply[0].toInt() shr 6) and 3 == 3) return null   // Server selbst nicht abgeglichen
        if (reply[1].toInt() and 0xFF !in 1..15) return null
        for (i in 0 until 8) if (reply[24 + i] != request[40 + i]) return null
        val serverIn = readTime(reply, 32)
        val serverOut = readTime(reply, 40)
        val trip = (received - sent) - (serverOut - serverIn)
        if (serverIn <= 0 || serverOut < serverIn || trip < 0 || trip > MAX_ROUND_TRIP) return null
        return ClockOffset(((serverIn - sent) + (serverOut - received)) / 2, trip / 2, received)
    }

    /** Die Messung mit dem kürzesten Weg ist die genaueste. */
    fun best(samples: List<ClockOffset>): ClockOffset? = samples.minByOrNull { it.uncertainty }

    /** Fragt den Zeitserver mehrmals. Nur auf einem Hintergrund-Thread. null = kein Netz oder keine Antwort. */
    fun measure(host: String = HOST, now: () -> Double = { System.currentTimeMillis() / 1000.0 }): ClockOffset? = runCatching {
        val address = InetAddress.getByName(host)
        val out = ArrayList<ClockOffset>()
        var failures = 0
        DatagramSocket().use { socket ->
            socket.soTimeout = 1500
            while (out.size < SAMPLES && failures < 3) {
                val start = now()
                val nano = System.nanoTime()
                val request = request(start)
                val reply = ByteArray(PACKET_SIZE)
                val ok = runCatching {
                    socket.send(DatagramPacket(request, request.size, address, PORT))
                    socket.receive(DatagramPacket(reply, reply.size))
                }.isSuccess
                // Laufzeit mit der gleichmäßigen Uhr messen, nicht mit der verstellbaren
                val end = start + (System.nanoTime() - nano) / 1e9
                val sample = if (ok) evaluate(request, reply, start, end) else null
                if (sample == null) failures++ else out += sample
            }
        }
        best(out)
    }.getOrNull()

    internal fun writeTime(b: ByteArray, at: Int, time: Double) {
        val whole = Math.floor(time).toLong()
        val seconds = whole + EPOCH
        val fraction = ((time - whole) * 4_294_967_296.0).toLong().coerceIn(0, 0xFFFFFFFFL)
        for (i in 0 until 4) {
            b[at + i] = (seconds shr (24 - 8 * i)).toByte()
            b[at + 4 + i] = (fraction shr (24 - 8 * i)).toByte()
        }
    }

    internal fun readTime(b: ByteArray, at: Int): Double {
        var s = 0L
        var f = 0L
        for (i in 0 until 4) { s = (s shl 8) or (b[at + i].toLong() and 0xFF); f = (f shl 8) or (b[at + 4 + i].toLong() and 0xFF) }
        if (s == 0L && f == 0L) return 0.0
        // Ab 2036 beginnt die Zählung von vorne
        if (s < 0x80000000L) s += 0x100000000L
        return (s - EPOCH) + f / 4_294_967_296.0
    }
}

/**
 * Wann ein Video wirklich begonnen hat: Die Kamera meldet unterwegs, wie viel sie schon aufgenommen hat. Jede Meldung kommt etwas
 * verspätet an, nie zu früh; die früheste daraus errechnete Startzeit stimmt deshalb am besten.
 */
class StartEstimator {
    var start: Double? = null
        private set

    fun add(now: Double, recorded: Double) {
        if (recorded <= 0) return
        val s = now - recorded
        start = start?.let { minOf(it, s) } ?: s
    }
}
