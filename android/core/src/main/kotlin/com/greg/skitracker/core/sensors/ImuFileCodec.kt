package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.domain.Time
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Binäres Format der IMU-Rohdaten (`.skimotion`), Begleitdatei zur `.skireplay`. Format siehe docs/formats.md.
 * Gegenstück zu `Core/Sensors/ImuFileCodec.swift`. Datumswerte in der Datei: Sekunden seit 1.1.2001 (Apple).
 * LZFSE-komprimierte Blöcke (auf iOS Standard aus) kann Android nicht lesen; sie werden übersprungen.
 */
object ImuFileCodec {
    private val MAGIC = "SKIM".toByteArray(Charsets.US_ASCII)
    const val VERSION = 1
    const val HEADER_SIZE = 20
    const val BYTES_PER_SAMPLE = 44
    const val FILE_EXTENSION = "skimotion"
    /** Sekunden zwischen 1.1.1970 und 1.1.2001. */
    const val APPLE_EPOCH = 978_307_200.0

    data class Header(val version: Int = VERSION, val referenceFrame: Int = 0, val sampleRate: Double, val startDate: Time)

    class DecodeException(message: String) : Exception(message)

    private fun le(size: Int) = ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN)

    fun encodeHeader(h: Header): ByteArray = le(HEADER_SIZE).apply {
        put(MAGIC)
        putShort(h.version.toShort())
        putShort(h.referenceFrame.toShort())
        putFloat(h.sampleRate.toFloat())
        putDouble(h.startDate - APPLE_EPOCH)
    }.array()

    fun encodeBlock(batch: ImuBatch): ByteArray {
        val length = 20 + batch.samples.size * BYTES_PER_SAMPLE
        val b = le(5 + length)
        b.put(0)
        b.putInt(length)
        b.putDouble(batch.timestamp - APPLE_EPOCH)
        b.putDouble(batch.anchorUptime)
        b.putInt(batch.samples.size)
        for (s in batch.samples) {
            b.putFloat((s.uptime - batch.anchorUptime).toFloat())
            for (v in doubleArrayOf(s.f.x, s.f.y, s.f.z, s.w.x, s.w.y, s.w.z, s.q.x, s.q.y, s.q.z, s.q.w)) b.putFloat(v.toFloat())
        }
        return b.array()
    }

    fun decodeHeader(data: ByteArray): Header {
        if (data.size < HEADER_SIZE || !data.copyOfRange(0, 4).contentEquals(MAGIC)) throw DecodeException("Keine IMU-Datei")
        val b = ByteBuffer.wrap(data, 4, HEADER_SIZE - 4).order(ByteOrder.LITTLE_ENDIAN)
        val v = b.short.toInt() and 0xFFFF
        if (v > VERSION) throw DecodeException("IMU-Version $v wird nicht unterstützt")
        val frame = b.short.toInt() and 0xFFFF
        val rate = b.float.toDouble()
        val start = b.double + APPLE_EPOCH
        return Header(v, frame, rate, start)
    }

    fun decode(data: ByteArray): Pair<Header, List<ImuBatch>> {
        val header = decodeHeader(data)
        val out = mutableListOf<ImuBatch>()
        forEachBlock(data) { out.add(it); true }
        return header to out
    }

    /** Nur die Pakete im Zeitraum (± 2 s Rand). */
    fun batches(data: ByteArray, from: Time, to: Time): List<ImuBatch> {
        val out = mutableListOf<ImuBatch>()
        forEachBlock(data, keep = { it >= from - 2 && it <= to + 2 }) { out.add(it); true }
        return out
    }

    /** Geht alle vollständigen Blöcke durch; ein abgeschnittener letzter Block wird übersprungen. */
    fun forEachBlock(data: ByteArray, keep: ((Time) -> Boolean)? = null, body: (ImuBatch) -> Boolean) {
        val buf = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        var o = HEADER_SIZE
        while (o + 5 <= data.size) {
            val flags = data[o].toInt()
            val length = buf.getInt(o + 1).toLong() and 0xFFFFFFFFL
            val start = o + 5
            if (length < 20 || start + length > data.size) return
            o = start + length.toInt()
            if (flags and 1 == 1) continue
            val anchor = buf.getDouble(start) + APPLE_EPOCH
            if (keep != null && !keep(anchor)) continue
            val batch = decodePayload(buf, start, length.toInt()) ?: continue
            if (!body(batch)) return
        }
    }

    private fun decodePayload(buf: ByteBuffer, start: Int, length: Int): ImuBatch? {
        val anchorDate = buf.getDouble(start) + APPLE_EPOCH
        val anchorUptime = buf.getDouble(start + 8)
        val count = buf.getInt(start + 16)
        if (count < 0 || 20 + count.toLong() * BYTES_PER_SAMPLE > length) return null
        val samples = ArrayList<ImuSample>(count)
        for (i in 0 until count) {
            val base = start + 20 + i * BYTES_PER_SAMPLE
            fun f(k: Int) = buf.getFloat(base + 4 * k).toDouble()
            samples.add(
                ImuSample(
                    uptime = anchorUptime + f(0),
                    f = Vector3(f(1), f(2), f(3)),
                    w = Vector3(f(4), f(5), f(6)),
                    q = Quaternion(f(7), f(8), f(9), f(10)),
                ),
            )
        }
        return ImuBatch(anchorDate, anchorUptime, samples)
    }
}

/** Schreibt `.skimotion` blockweise, gepuffert (höchstens alle 30 s oder 512 KB auf die Platte). */
class ImuFileWriter(val file: File, header: ImuFileCodec.Header) {
    private var out: FileOutputStream?
    private val pending = java.io.ByteArrayOutputStream()
    private var lastFlush = System.currentTimeMillis()

    init {
        if (!file.exists()) file.writeBytes(ImuFileCodec.encodeHeader(header))
        out = FileOutputStream(file, true)
    }

    @Synchronized
    fun append(batch: ImuBatch) {
        pending.write(ImuFileCodec.encodeBlock(batch))
        if (pending.size() >= FLUSH_BYTES || System.currentTimeMillis() - lastFlush >= FLUSH_INTERVAL_MS) flush()
    }

    @Synchronized
    fun flush() {
        lastFlush = System.currentTimeMillis()
        val o = out ?: return
        if (pending.size() == 0) return
        pending.writeTo(o)
        o.flush()
        pending.reset()
    }

    @Synchronized
    fun close() {
        flush()
        out?.close()
        out = null
    }

    companion object {
        const val FLUSH_INTERVAL_MS = 30_000L
        const val FLUSH_BYTES = 512 * 1024
    }
}
