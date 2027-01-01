package com.greg.skitracker.core.band

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import java.io.BufferedWriter
import java.io.File

/**
 * Bewegungsdaten eines Huawei Band 8, wie sie die App „Gadgetbridge IMU“ auf demselben Handy über TCP ausgibt (JSON-Zeilen).
 * Nur für den Band-Test unter Berg → Übersicht → Huawei Band, siehe docs/features/band-test.md.
 */
object BandSensor {
    const val ACCELERATION = 33
    const val GYROSCOPE = 34

    /** Rohwert → g (±8 g auf 16 Bit; von Greg gemessen 0,0023928226 m/s² je Schritt). */
    const val ACCELERATION_G = 0.0023928226 / 9.80665
    /** Rohwert → rad/s (von Greg eingemessen: 0,07085 °/s je Schritt). */
    const val GYROSCOPE_RAD = 0.07085 * Math.PI / 180

    /** Steht beim Einschalten des Gyroskops auf mindestens zwei Achsen: keine Messung. */
    const val INVALID: Short = Short.MIN_VALUE

    fun isValid(x: Short, y: Short, z: Short): Boolean = listOf(x, y, z).count { it == INVALID } < 2
}

/** Ein Paket vom Band: mehrere Messungen, aber nur ein Zeitstempel. Zeiten in ms seit 1970. */
class BandPacket(
    val sensor: Int,
    /** Uhr des Bands. */
    val bandTime: Long,
    /** Empfangen in Gadgetbridge (Uhr des Handys). */
    val phoneTime: Long,
    /** Angekommen in Skitracker (Uhr des Handys). */
    val appTime: Long,
    /** Fortlaufender Zähler aus dem Paketkopf, falls lesbar. */
    val counter: Long?,
    /** x, y, z, x, y, z, … als Rohwerte. */
    val values: ShortArray,
) {
    val count: Int get() = values.size / 3
}

sealed interface BandMessage {
    class Data(val packet: BandPacket) : BandMessage
    /** Paket in einem unbekannten Format. */
    data object Unreadable : BandMessage
    data class Info(val text: String) : BandMessage
    data object Ping : BandMessage
}

object BandStreamParser {
    private val json = Json { ignoreUnknownKeys = true }

    /** Eine Zeile vom Server; null = keine gültige Zeile. */
    fun parse(line: String, now: Long): BandMessage? {
        val o = runCatching { json.parseToJsonElement(line).jsonObject }.getOrNull() ?: return null
        fun prim(key: String) = o[key] as? JsonPrimitive
        return when (prim("type")?.contentOrNull) {
            "data" -> {
                val sensor = prim("sensor")?.intOrNull ?: return BandMessage.Unreadable
                val band = prim("t_band")?.longOrNull ?: return BandMessage.Unreadable
                val list = (o["xyz"] as? JsonArray)?.map { (it as? JsonPrimitive)?.intOrNull ?: return BandMessage.Unreadable }
                if (list.isNullOrEmpty() || list.size % 3 != 0 || list.any { it !in Short.MIN_VALUE..Short.MAX_VALUE }) return BandMessage.Unreadable
                BandMessage.Data(
                    BandPacket(sensor, band, prim("t_phone")?.longOrNull ?: now, now, prim("hex")?.contentOrNull?.let { counter(it, sensor, band) },
                        ShortArray(list.size) { list[it].toShort() }),
                )
            }
            "ping" -> BandMessage.Ping
            null -> null
            else -> BandMessage.Info(line.take(200))
        }
    }

    /**
     * Zähler aus dem Paketkopf (Sensor-ID 1 Byte, Zähler 8, Uhrzeit 8, Big Endian). Nur wenn Sensor und Uhrzeit im Kopf zu den
     * Feldern der Zeile passen, sonst enthält `hex` etwas anderes.
     */
    internal fun counter(hex: String, sensor: Int, bandTime: Long): Long? {
        if (hex.length < 34) return null
        val id = hex.substring(0, 2).toIntOrNull(16)
        val time = hex.substring(18, 34).toULongOrNull(16)?.toLong()
        return if (id == sensor && time == bandTime) hex.substring(2, 18).toULongOrNull(16)?.toLong()?.takeIf { it >= 0 } else null
    }
}

/**
 * Datei `.skiband` neben der `.skireplay` eines Tages (Format in docs/formats.md): Kopfzeile, dann je Paket
 * `Sensor,Bandzeit,Handyzeit,Appzeit,Zähler,x,y,z,…` und Ereignisse als `#,Appzeit,Text`.
 */
object BandFile {
    const val FILE_EXTENSION = "skiband"
    const val HEADER = "skiband,1"

    fun line(p: BandPacket): String = buildString(40 + p.values.size * 6) {
        append(p.sensor).append(',').append(p.bandTime).append(',').append(p.phoneTime).append(',').append(p.appTime).append(',')
        p.counter?.let { append(it) }
        for (v in p.values) append(',').append(v.toInt())
    }

    data class Event(val time: Long, val text: String)

    /** Liest Zeile für Zeile (ein ganzer Skitag passt nicht als Text in den Speicher); kaputte Zeilen werden übersprungen. */
    fun read(file: File, onEvent: (Event) -> Unit = {}, onPacket: (BandPacket) -> Unit) {
        file.bufferedReader().use { r ->
            require(r.readLine() == HEADER) { "Keine Band-Aufnahme" }
            while (true) {
                val line = r.readLine() ?: break
                if (line.startsWith("#,")) {
                    val parts = line.split(',', limit = 3)
                    parts.getOrNull(1)?.toLongOrNull()?.let { onEvent(Event(it, parts.getOrElse(2) { "" })) }
                } else packet(line)?.let(onPacket)
            }
        }
    }

    internal fun packet(line: String): BandPacket? {
        val p = line.split(',')
        if (p.size < 8 || (p.size - 5) % 3 != 0) return null
        val values = ShortArray(p.size - 5)
        for (i in values.indices) values[i] = p[i + 5].toShortOrNull() ?: return null
        return BandPacket(p[0].toIntOrNull() ?: return null, p[1].toLongOrNull() ?: return null, p[2].toLongOrNull() ?: return null,
            p[3].toLongOrNull() ?: return null, p[4].toLongOrNull(), values)
    }
}

/** Schreibt eine `.skiband`-Datei, höchstens alle 5 s auf die Platte. */
class BandFileWriter(val file: File) {
    private val out: BufferedWriter
    private var lastFlush = System.currentTimeMillis()
    private var closed = false

    init {
        file.parentFile?.mkdirs()
        out = file.bufferedWriter()
        out.write(BandFile.HEADER + "\n")
        out.flush()
    }

    @Synchronized fun packet(p: BandPacket) = write(BandFile.line(p))

    @Synchronized fun event(time: Long, text: String) = write("#,$time,${text.replace('\n', ' ')}")

    private fun write(line: String) {
        if (closed) return
        out.write(line); out.write("\n")
        if (System.currentTimeMillis() - lastFlush >= 5_000) { out.flush(); lastFlush = System.currentTimeMillis() }
    }

    @Synchronized fun close() { if (!closed) { closed = true; out.close() } }
}
