package com.greg.skitracker.core.coach

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Kopf einer Clip-Datei. Schlüssel auf iOS und Android gleich, siehe `docs/formats.md`. */
@Serializable
data class ClipHeader(
    val id: String,
    /** Beginn des Videos, Sekunden seit 1970, schon auf die echte Uhrzeit umgerechnet, falls [uncertainty] gesetzt ist. */
    val start: Double,
    /** Länge, s. */
    val duration: Double,
    /** Genauigkeit der Uhrzeit, s; null = die Uhr des filmenden Handys wurde nicht verglichen. */
    val uncertainty: Double? = null,
    /** Standort der Kamera, falls bekannt. */
    val lat: Double? = null,
    val lon: Double? = null,
    /** Name der filmenden Person, falls eingetragen. */
    val filmer: String? = null,
    val v: Int = 1,
)

/** `.skiclip`: Video samt Aufnahmezeit in einer Datei. Messenger schreiben fremde Dateien nicht um, Videos schon. */
object ClipFile {
    const val EXTENSION = "skiclip"
    private val MAGIC = "SKCLIP1\n".toByteArray()
    private const val MAX_HEADER = 65_536
    const val MAX_VIDEO = 500_000_000L
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }

    class Broken(message: String) : Exception(message)

    fun write(header: ClipHeader, video: File, out: OutputStream) {
        val head = json.encodeToString(ClipHeader.serializer(), header).toByteArray()
        out.write(MAGIC)
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(head.size).array())
        out.write(head)
        video.inputStream().use { it.copyTo(out) }
    }

    /** Liest den Kopf und schreibt das Video nach [video]. */
    fun read(input: InputStream, video: File): ClipHeader {
        if (!read(input, MAGIC.size).contentEquals(MAGIC)) throw Broken("Das ist kein Clip aus Skitracker.")
        val length = ByteBuffer.wrap(read(input, 4)).order(ByteOrder.LITTLE_ENDIAN).int
        if (length !in 2..MAX_HEADER) throw Broken("Der Clip ist beschädigt.")
        val header = runCatching { json.decodeFromString(ClipHeader.serializer(), read(input, length).decodeToString()) }
            .getOrElse { throw Broken("Der Clip ist beschädigt.") }
        check(header)
        var size = 0L
        video.outputStream().use { out ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                size += n
                if (size > MAX_VIDEO) throw Broken("Der Clip ist zu groß.")
                out.write(buffer, 0, n)
            }
        }
        if (size == 0L) throw Broken("Im Clip fehlt das Video.")
        return header
    }

    /** Prüft einen Kopf von einem anderen Handy. */
    fun check(header: ClipHeader) {
        if (header.v != 1) throw Broken("Der Clip kommt aus einer neueren Version. Bitte Skitracker aktualisieren.")
        // Die Kennung wird zum Ordnernamen
        if (!Regex("[A-Za-z0-9-]{8,64}").matches(header.id) || !(header.duration > 0 && header.duration < 3600) || !header.start.isFinite()) throw Broken("Der Clip ist beschädigt.")
    }

    private fun read(input: InputStream, count: Int): ByteArray {
        val out = ByteArrayOutputStream(count)
        val buffer = ByteArray(minOf(count, 8192))
        while (out.size() < count) {
            val n = input.read(buffer, 0, minOf(buffer.size, count - out.size()))
            if (n < 0) throw Broken("Das ist kein Clip aus Skitracker.").initCause(EOFException())
            out.write(buffer, 0, n)
        }
        return out.toByteArray()
    }
}
