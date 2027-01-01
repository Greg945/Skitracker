package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.GapDistance
import com.greg.skitracker.core.tracking.TrackPoint
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.floor
import kotlin.math.roundToLong

/**
 * Ein Skitag als FIT-Datei (Format von Garmin), z. B. zum Hochladen bei Strava (wie `FITActivity.swift`). FIT statt GPX, weil nur
 * dort die Sportart eindeutig in der Datei steht: Strava liest sie aus `session.sport`.
 *
 * Aufbau: Kopf (14 Byte), dann Nachrichten (je Art eine Definition, danach die Werte, Little Endian), am Ende eine Prüfsumme.
 * [distance], [ascent], [descent] und [maxSpeed] sind die Kennzahlen des Tages wie in der App (Meter und m/s).
 */
class FitActivity(
    private val points: List<TrackPoint>,
    private val sport: Sport,
    private val distance: Double,
    private val ascent: Double,
    private val descent: Double,
    private val maxSpeed: Double,
) {
    /** [fitValue]: Wert von `sport` im FIT-Profil. */
    enum class Sport(val fitValue: Int) { SKI(13), SNOWBOARD(14) }

    /** null bei weniger als zwei brauchbaren Punkten. */
    fun data(zone: ZoneId = ZoneId.systemDefault()): ByteArray? {
        val records = records()
        val first = records.firstOrNull() ?: return null
        val last = records.last()
        if (last.time <= first.time) return null
        val duration = (last.time - first.time) * 1000
        val average = uint16(last.distance / (last.time - first.time) * 1000)
        val top = uint16(maxSpeed * 1000)
        val up = uint16(ascent)
        val down = uint16(descent)
        val meters = centimeters(last.distance)

        val w = Writer()
        // file_id: Aktivität, Hersteller „development“
        w.define(0, 0, 0 to Base.ENUM, 1 to Base.UINT16, 2 to Base.UINT16, 3 to Base.UINT32Z, 4 to Base.UINT32)
        w.write(0, 4, 255, 1, first.time, first.time)
        // event: Uhr läuft
        w.define(1, 21, 253 to Base.UINT32, 0 to Base.ENUM, 1 to Base.ENUM)
        w.write(1, first.time, 0, 0)
        // record: Zeit, Ort, Höhe, Strecke, Tempo
        w.define(2, 20, 253 to Base.UINT32, 0 to Base.SINT32, 1 to Base.SINT32, 2 to Base.UINT16, 5 to Base.UINT32, 6 to Base.UINT16)
        for (r in records) w.write(2, r.time, r.latitude, r.longitude, r.altitude, centimeters(r.distance), r.speed)
        w.write(1, last.time, 0, 4)
        // lap
        w.define(
            3, 19, 254 to Base.UINT16, 253 to Base.UINT32, 0 to Base.ENUM, 1 to Base.ENUM, 2 to Base.UINT32, 3 to Base.SINT32, 4 to Base.SINT32,
            7 to Base.UINT32, 8 to Base.UINT32, 9 to Base.UINT32, 13 to Base.UINT16, 14 to Base.UINT16, 21 to Base.UINT16, 22 to Base.UINT16, 25 to Base.ENUM,
        )
        w.write(3, 0, last.time, 9, 1, first.time, first.latitude, first.longitude, duration, duration, meters, average, top, up, down, sport.fitValue)
        // session
        w.define(
            4, 18, 254 to Base.UINT16, 253 to Base.UINT32, 0 to Base.ENUM, 1 to Base.ENUM, 2 to Base.UINT32, 3 to Base.SINT32, 4 to Base.SINT32,
            5 to Base.ENUM, 6 to Base.ENUM, 7 to Base.UINT32, 8 to Base.UINT32, 9 to Base.UINT32, 14 to Base.UINT16, 15 to Base.UINT16,
            22 to Base.UINT16, 23 to Base.UINT16, 25 to Base.UINT16, 26 to Base.UINT16, 28 to Base.ENUM,
        )
        w.write(
            4, 0, last.time, 8, 1, first.time, first.latitude, first.longitude,
            sport.fitValue, 0, duration, duration, meters, average, top, up, down, 0, 1, 0,
        )
        // activity, mit der Ortszeit
        val offset = zone.rules.getOffset(Instant.ofEpochSecond(last.time + EPOCH)).totalSeconds
        w.define(5, 34, 253 to Base.UINT32, 0 to Base.UINT32, 1 to Base.UINT16, 2 to Base.ENUM, 3 to Base.ENUM, 4 to Base.ENUM, 5 to Base.UINT32)
        w.write(5, last.time, duration, 1, 0, 26, 1, last.time + offset)
        return w.file()
    }

    private class Record(val time: Long, val latitude: Long, val longitude: Long, val altitude: Long, var distance: Double, val speed: Long)

    /** Höchstens ein Punkt je Sekunde (feiner kennt FIT die Zeit nicht), Strecke fortlaufend bis zur Strecke des Tages. */
    private fun records(): List<Record> {
        val usable = points.filter {
            it.coordinate.latitude.isFinite() && it.coordinate.longitude.isFinite() && it.altitude.isFinite() && it.speed.isFinite() &&
                it.timestamp >= EPOCH
        }
        val steps = usable.indices.map { i ->
            if (i == 0) return@map 0.0
            val q = usable[i - 1]
            val p = usable[i]
            val dt = p.timestamp - q.timestamp
            // Aus dem Tempo, denn die Orte zittern im Stand. Über eine Lücke zählt die Luftlinie.
            if (dt <= 0) 0.0 else if (dt <= GapDistance.SHORT_STEP) (q.speed + p.speed) / 2 * dt else GeoMath.distance(q.coordinate, p.coordinate)
        }
        val raw = steps.sum()
        val scale = if (raw > 0 && distance > 0) distance / raw else 1.0
        val out = ArrayList<Record>(usable.size)
        var driven = 0.0
        for ((p, step) in usable.zip(steps)) {
            driven += step * scale
            val time = floor(p.timestamp - EPOCH).toLong().coerceAtMost(UINT32_MAX)
            val last = out.lastOrNull()
            if (last != null && time <= last.time) {
                // Die Strecke des ausgelassenen Punkts bleibt erhalten.
                if (time == last.time) last.distance = driven
                continue
            }
            out += Record(
                time, semicircles(p.coordinate.latitude), semicircles(p.coordinate.longitude),
                uint16((p.altitude + 500) * 5), driven, uint16(p.speed * 1000),
            )
        }
        return out
    }

    private enum class Base(val code: Int, val size: Int) { ENUM(0x00, 1), UINT16(0x84, 2), SINT32(0x85, 4), UINT32(0x86, 4), UINT32Z(0x8C, 4) }

    private class Writer {
        private val body = ByteArrayOutputStream()
        private val sizes = HashMap<Int, List<Int>>()

        fun define(local: Int, message: Int, vararg fields: Pair<Int, Base>) {
            body.write(0x40 or local)
            body.write(0)
            body.write(0)
            append(message.toLong(), 2)
            body.write(fields.size)
            for ((number, type) in fields) { body.write(number); body.write(type.size); body.write(type.code) }
            sizes[local] = fields.map { it.second.size }
        }

        fun write(local: Int, vararg values: Number) {
            val sizes = sizes.getValue(local)
            require(sizes.size == values.size)
            body.write(local)
            for ((value, size) in values.zip(sizes)) append(value.toLong(), size)
        }

        private fun append(value: Long, size: Int) { for (i in 0 until size) body.write((value shr (8 * i)).toInt() and 0xFF) }

        fun file(): ByteArray {
            // Kopf: Länge, Protokoll 2.0, Profil 21.40, Länge der Daten, „.FIT“, Prüfsumme des Kopfs
            val out = ByteArrayOutputStream()
            fun little(value: Int, size: Int) { for (i in 0 until size) out.write((value shr (8 * i)) and 0xFF) }
            out.write(14)
            out.write(0x20)
            little(2140, 2)
            little(body.size(), 4)
            out.write(".FIT".toByteArray(Charsets.US_ASCII))
            little(crc(out.toByteArray()), 2)
            body.writeTo(out)
            little(crc(out.toByteArray()), 2)
            return out.toByteArray()
        }
    }

    companion object {
        /** FIT zählt Sekunden ab dem 31.12.1989, 0 Uhr UTC. */
        const val EPOCH = 631_065_600L
        private const val UINT32_MAX = 0xFFFF_FFFFL

        // Mit Uhrzeit: Strava erkennt Dateien auch am Namen, und ein Tag kann zwei Aufzeichnungen haben.
        fun fileName(date: Double, zone: ZoneId = ZoneId.systemDefault()): String =
            "Skitag_" + DateTimeFormatter.ofPattern("yyyy-MM-dd_HHmm", Locale.ROOT).format(Instant.ofEpochSecond(date.toLong()).atZone(zone)) + ".fit"

        private fun uint16(v: Double): Long = v.roundToLong().coerceIn(0, 0xFFFF)
        private fun centimeters(meters: Double): Long = (meters * 100).roundToLong().coerceIn(0, UINT32_MAX)
        private fun semicircles(degrees: Double): Long =
            (degrees * 2_147_483_648 / 180).roundToLong().coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong())

        private val crcTable = intArrayOf(
            0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, 0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
        )

        /** Prüfsumme nach dem FIT-Protokoll (CRC-16, je 4 Bit). */
        internal fun crc(bytes: ByteArray): Int {
            var crc = 0
            for (b in bytes) for (nibble in intArrayOf(b.toInt() and 0xF, (b.toInt() shr 4) and 0xF)) {
                crc = (crc shr 4) xor crcTable[crc and 0xF] xor crcTable[nibble]
            }
            return crc
        }
    }
}
