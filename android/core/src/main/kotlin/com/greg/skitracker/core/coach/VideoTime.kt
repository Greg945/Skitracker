package com.greg.skitracker.core.coach

import java.io.EOFException
import java.io.InputStream
import java.nio.ByteBuffer
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter

/**
 * Wann eine Videodatei (MP4, MOV) aufgenommen wurde. iPhones schreiben den Beginn auf die Sekunde genau hinein. Android trägt
 * die Zeit erst beim Beenden ein, dort zählt also Ende minus Länge.
 */
object VideoTime {
    private const val MAX_MOOV = 32 shl 20
    /** Sekunden zwischen 1904 (MP4) und 1970. */
    private const val MP4_EPOCH = 2_082_844_800.0
    private const val YEAR_2010 = 1_262_304_000.0
    private const val APPLE_DATE = "com.apple.quicktime.creationdate"
    private val date = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss[XXX][XX]")

    /** Beginn der Aufnahme, Sekunden seit 1970; null = steht nicht drin. */
    fun start(input: InputStream): Double? = try { find(input) } catch (_: Exception) { null }

    private fun find(input: InputStream): Double? {
        var quickTime = false
        while (true) {
            val head = ByteBuffer.wrap(bytes(input, 8))
            var size = head.int.toLong() and 0xFFFFFFFFL
            val type = head.int
            var used = 8L
            if (size == 1L) { size = ByteBuffer.wrap(bytes(input, 8)).long; used = 16 }
            when (type) {
                code("ftyp") -> {
                    val body = bytes(input, (size - used).toInt().coerceIn(4, 1024))
                    quickTime = body.copyOf(4).decodeToString() == "qt  "
                    used += body.size
                }
                code("moov") -> {
                    if (size - used !in 8..MAX_MOOV) return null
                    return read(ByteBuffer.wrap(bytes(input, (size - used).toInt())), quickTime)
                }
            }
            if (size < used) return null   // 0 = bis zum Dateiende, danach kommt kein „moov“ mehr
            skip(input, size - used)
        }
    }

    private fun read(moov: ByteBuffer, quickTime: Boolean): Double? {
        var fromHeader: Double? = null
        for ((type, box) in children(moov)) when (type) {
            code("meta") -> appleDate(box)?.let { return plausible(it) }
            // Umgepackte Videos haben den Eintrag eine Ebene tiefer
            code("udta") -> children(box).firstOrNull { it.first == code("meta") }?.let { appleDate(it.second) }?.let { return plausible(it) }
            code("mvhd") -> {
                val long = box.get(0).toInt() == 1
                val created = if (long) box.getLong(4).toDouble() else (box.getInt(4).toLong() and 0xFFFFFFFFL).toDouble()
                val scale = box.getInt(if (long) 20 else 12)
                val length = if (long) box.getLong(24).toDouble() else (box.getInt(16).toLong() and 0xFFFFFFFFL).toDouble()
                if (scale > 0) fromHeader = plausible(created - MP4_EPOCH - if (quickTime) 0.0 else length / scale)
            }
        }
        return fromHeader
    }

    private fun appleDate(meta: ByteBuffer): Double? {
        // In MP4 stehen vor den Kästen vier Byte Version, in MOV nicht
        val plain = meta.remaining() >= 8 && meta.getInt(4) == code("hdlr")
        val boxes = children(if (plain) meta else meta.duplicate().apply { position(4) }.slice())
        val keys = boxes.firstOrNull { it.first == code("keys") }?.second ?: return null
        var at = 8
        var index = 0
        for (i in 1..keys.getInt(4)) {
            val size = keys.getInt(at)
            if (size < 8) return null
            if (text(keys, at + 8, size - 8) == APPLE_DATE) { index = i; break }
            at += size
        }
        val item = boxes.firstOrNull { it.first == code("ilst") }?.second?.let { list -> children(list).firstOrNull { it.first == index }?.second } ?: return null
        val data = children(item).firstOrNull { it.first == code("data") }?.second ?: return null
        return OffsetDateTime.parse(text(data, 8, data.remaining() - 8), date).toEpochSecond().toDouble()
    }

    private fun plausible(t: Double) = t.takeIf { it > YEAR_2010 }

    private fun children(parent: ByteBuffer): List<Pair<Int, ByteBuffer>> {
        val out = ArrayList<Pair<Int, ByteBuffer>>()
        var at = 0
        while (at + 8 <= parent.limit()) {
            val size = parent.getInt(at)
            if (size < 8 || size > parent.limit() - at) break
            out += parent.getInt(at + 4) to parent.duplicate().apply { position(at + 8); limit(at + size) }.slice()
            at += size
        }
        return out
    }

    private fun code(s: String) = ByteBuffer.wrap(s.toByteArray(Charsets.US_ASCII)).int
    private fun text(b: ByteBuffer, at: Int, count: Int) = ByteArray(count).also { b.duplicate().apply { position(at) }.get(it) }.decodeToString()

    private fun bytes(input: InputStream, count: Int): ByteArray {
        val out = ByteArray(count)
        var n = 0
        while (n < count) { val r = input.read(out, n, count - n); if (r < 0) throw EOFException(); n += r }
        return out
    }

    private fun skip(input: InputStream, count: Long) {
        var left = count
        while (left > 0) {
            val n = input.skip(left)
            if (n > 0) left -= n else { if (input.read() < 0) throw EOFException(); left-- }
        }
    }
}
