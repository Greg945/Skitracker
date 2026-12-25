package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.tracking.VerticalEstimator
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.helpers.DefaultHandler
import java.io.StringReader
import java.time.OffsetDateTime
import javax.xml.parsers.SAXParserFactory
import kotlin.math.max

/**
 * Liest Skitage aus GPX-Dateien anderer Apps (wie `GPXImport.swift`, iOS 4.77). GPX kennt je Punkt nur Ort, Höhe und Zeit; Tempo steht, wenn
 * überhaupt, in Erweiterungen mit wechselnden Namen und Einheiten. Deshalb gilt es nur, wenn es zu den Orten passt.
 */
object GpxImport {
    class File(
        /** Programm, das die Datei geschrieben hat. */
        val creator: String?,
        val readings: List<LocationReading>,
    )

    enum class Problem(val text: String) {
        UNREADABLE("Das ist keine lesbare GPX-Datei."),
        NO_TIMES("In der Datei fehlen die Uhrzeiten. Exportiere eine Aufzeichnung, keine geplante Route."),
        NO_ALTITUDES("In der Datei fehlen die Höhen, ohne sie lassen sich keine Abfahrten erkennen."),
    }

    class ImportException(val problem: Problem) : Exception(problem.text)

    /** Längere Pause = neuer Skitag, s. */
    const val DAY_GAP = 5 * 3600.0
    /** Angenommene Genauigkeit, wenn die Datei keine nennt, m bzw. m/s. */
    const val ACCURACY = 10.0
    const val SPEED_ACCURACY = 0.5

    fun read(data: ByteArray): File {
        val reader = Reader()
        val parsed = runCatching {
            SAXParserFactory.newInstance().apply { isNamespaceAware = true }.newSAXParser().parse(data.inputStream(), reader)
        }
        if (parsed.isFailure || !reader.isGpx) throw ImportException(Problem.UNREADABLE)
        // Einzelne Spuren (je Abfahrt eine) stehen nicht immer in der Reihenfolge der Zeit
        val readings = reader.points.filter { it.time != null && it.coordinate.isValid }.map { p ->
            LocationReading(p.time!!, p.coordinate, p.elevation, p.accuracy ?: ACCURACY, speed = p.speed, speedAccuracy = p.speed?.let { SPEED_ACCURACY })
        }.sortedBy { it.timestamp }
        if (readings.isEmpty()) throw ImportException(Problem.NO_TIMES)
        if (readings.count { it.altitude != null } * 2 <= readings.size) throw ImportException(Problem.NO_ALTITUDES)
        val factor = speedFactor(readings)
        return File(reader.creator, readings.map { r ->
            val speed = if (factor == null) null else r.speed?.let { it * factor }
            r.copy(speed = speed, speedAccuracy = if (speed == null) null else r.speedAccuracy)
        })
    }

    /** Je Skitag eine Liste. */
    fun days(readings: List<LocationReading>): List<List<LocationReading>> {
        val out = mutableListOf<MutableList<LocationReading>>()
        for (r in readings) {
            val current = out.lastOrNull()
            if (current != null && r.timestamp - current.last().timestamp <= DAY_GAP) current += r else out += mutableListOf(r)
        }
        return out
    }

    /** Einheit des Tempos aus dem Vergleich mit den Orten: 1 = m/s, 1/3,6 = km/h; null = passt nicht dazu, dann zählen nur die Orte. */
    fun speedFactor(readings: List<LocationReading>): Double? {
        val ratios = mutableListOf<Double>()
        for (i in 5 until readings.size) {
            // Über mehrere Punkte, sonst überwiegt das Zittern der Orte
            val a = readings[i - 5]
            val b = readings[i]
            val dt = b.timestamp - a.timestamp
            if (dt <= 0 || dt > 60) continue
            val own = readings.subList(i - 5, i + 1).mapNotNull { it.speed }
            if (own.size < 6) continue
            val moved = GeoMath.distance(a.coordinate, b.coordinate) / dt
            if (moved > 3) ratios += own.average() / moved
        }
        if (ratios.size < 20) return null
        return when (VerticalEstimator.median(ratios)) {
            in 0.8..1.4 -> 1.0
            in 2.9..4.6 -> 1 / 3.6
            else -> null
        }
    }

    private class Reader : DefaultHandler() {
        class Point(val coordinate: GeoPoint) {
            var elevation: Double? = null
            var time: Time? = null
            var speed: Double? = null
            var accuracy: Double? = null
        }

        var isGpx = false
        var creator: String? = null
        val points = mutableListOf<Point>()
        private var point: Point? = null
        private val text = StringBuilder()

        /** Nichts von außen nachladen. */
        override fun resolveEntity(publicId: String?, systemId: String?) = InputSource(StringReader(""))

        override fun startElement(uri: String?, localName: String?, qName: String?, attributes: Attributes) {
            text.setLength(0)
            when (name(localName, qName)) {
                "gpx" -> { isGpx = true; creator = attributes.getValue("creator") }
                "trkpt" -> {
                    val lat = number(attributes.getValue("lat"))
                    val lon = number(attributes.getValue("lon"))
                    point = if (lat != null && lon != null) Point(GeoPoint(lat, lon)) else null
                }
                // Manche schreiben die Messwerte als Attribute einer Erweiterung
                else -> if (point != null) for (i in 0 until attributes.length) {
                    set(name(attributes.getLocalName(i), attributes.getQName(i)), attributes.getValue(i))
                }
            }
        }

        override fun characters(ch: CharArray, start: Int, length: Int) { text.append(ch, start, length) }

        override fun endElement(uri: String?, localName: String?, qName: String?) {
            val name = name(localName, qName)
            val p = point
            if (name == "trkpt") {
                p?.let { points += it }
                point = null
            } else if (p != null) {
                val value = text.trim().toString()
                when (name) {
                    "ele" -> p.elevation = number(value)
                    "time" -> p.time = runCatching { OffsetDateTime.parse(value).toInstant() }.getOrNull()?.let { it.epochSecond + it.nano / 1e9 }
                    else -> set(name, value)
                }
            }
            text.setLength(0)
        }

        /** Name ohne Präfix (gpxtpx:, ns3: …). */
        private fun name(local: String?, qualified: String?) = (local?.ifEmpty { null } ?: qualified ?: "").substringAfterLast(':')

        private fun set(name: String, value: String?) {
            val v = number(value)?.takeIf { it >= 0 } ?: return
            val p = point ?: return
            when (name.lowercase()) {
                "speed" -> p.speed = v
                "hacc" -> p.accuracy = max(v, 1.0)
                "hdop" -> if (p.accuracy == null) p.accuracy = max(v * 5, 3.0)   // grob: 5 m je Einheit
            }
        }

        private fun number(s: String?): Double? = s?.trim()?.toDoubleOrNull()?.takeIf { it.isFinite() }
    }
}
