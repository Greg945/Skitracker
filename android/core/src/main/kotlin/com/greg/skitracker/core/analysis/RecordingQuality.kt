package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.AltitudeSource
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/**
 * Wie gut ein Skitag aufgezeichnet wurde (wie `RecordingQuality.swift`): GPS-Genauigkeit, Messrate, Lücken und woher
 * die Höhe kam. Rechnet nur aus den gespeicherten Trackpunkten, geht also auch für alte Tage.
 */
class RecordingQuality(points: List<TrackPoint>, segments: List<Segment>) {
    /** Zeitraum ohne GPS-Punkt; [distance] = Luftlinie zwischen dem Punkt davor und danach, m. */
    data class Gap(val start: Time, val end: Time, val distance: Double, val kind: SegmentKind) {
        val duration: Double get() = end - start
    }

    /** Verteilung einer Messgröße. */
    data class Spread(val median: Double, val p95: Double, val worst: Double) {
        companion object {
            fun of(values: List<Double>): Spread? {
                if (values.isEmpty()) return null
                val s = values.sorted()
                return Spread(s[s.size / 2], s[min(s.size - 1, (s.size * 0.95).toInt())], s.last())
            }
        }
    }

    /** Zeit je Tempo-Stufe von 10 km/h, nur Abfahrten. */
    data class SpeedBin(val from: Int, val seconds: Double)

    enum class Rating(val title: String) { GOOD("gut"), FAIR("mittel"), POOR("schwach") }

    val fixes: Int
    /** Stand-Punkte der Engine ohne neue GPS-Messung. */
    val heldPoints: Int
    val horizontal: Spread?
    val vertical: Spread?
    /** Anteil der Punkte mit Höhe aus dem GPS statt vom Barometer, 0…1 (null bei alten Tagen ohne Angabe). */
    val gpsAltitudeShare: Double?
    /** Üblicher Abstand zweier Punkte in Abfahrten, s. */
    val runInterval: Spread?
    /** Anteil der Abfahrtszeit, für den höchstens [COVERED_INTERVAL] s bis zum nächsten Punkt vergehen, 0…1. */
    val runCoverage: Double?
    val gaps: List<Gap>
    val speedBins: List<SpeedBin>

    init {
        val measured = points.filter { !isHeld(it) }
        fixes = measured.size
        heldPoints = points.size - measured.size
        horizontal = Spread.of(measured.map { it.horizontalAccuracy })
        vertical = Spread.of(measured.mapNotNull { it.gpsVerticalAccuracy })
        val sources = points.mapNotNull { it.altitudeSource }
        gpsAltitudeShare = if (sources.isEmpty()) null else sources.count { it == AltitudeSource.GPS }.toDouble() / sources.size

        val intervals = mutableListOf<Double>()
        var covered = 0.0
        var total = 0.0
        val bins = mutableMapOf<Int, Double>()
        val gaps = mutableListOf<Gap>()
        for (s in segments) {
            if (s.startIndex > s.endIndex || s.endIndex >= points.size) continue
            val isRun = s.kind == SegmentKind.RUN
            // Der Schritt zum nächsten Abschnitt gehört noch zu diesem.
            for (i in s.startIndex until min(s.endIndex + 1, points.size - 1)) {
                val a = points[i]
                val b = points[i + 1]
                val dt = b.timestamp - a.timestamp
                if (dt <= 0) continue
                if (isRun) {
                    intervals += dt
                    total += dt
                    if (dt <= COVERED_INTERVAL) covered += dt
                    if (dt <= GAP_IN_RUN) { val k = (a.speed * 3.6 / 10).toInt() * 10; bins[k] = (bins[k] ?: 0.0) + dt }
                }
                if (dt >= (if (isRun) GAP_IN_RUN else GAP_ELSEWHERE)) {
                    gaps += Gap(a.timestamp, b.timestamp, GeoMath.distance(a.coordinate, b.coordinate), s.kind)
                }
            }
        }
        this.gaps = gaps
        runInterval = Spread.of(intervals)
        runCoverage = if (total > 0) covered / total else null
        val top = bins.keys.maxOrNull()
        speedBins = if (top == null) emptyList() else (0..top step 10).map { SpeedBin(it, bins[it] ?: 0.0) }
    }

    /** Gesamturteil: gut heißt, Tempo und Pistenzuordnung sind verlässlich. */
    val rating: Rating?
        get() {
            val h = horizontal ?: return null
            val coverage = runCoverage ?: 1.0
            if (h.median <= 8 && coverage >= 0.95) return Rating.GOOD
            return if (h.median <= 15 && coverage >= 0.8) Rating.FAIR else Rating.POOR
        }

    companion object {
        const val COVERED_INTERVAL = 3.0
        /** Ab dieser Dauer ist es eine Lücke: in Abfahrten strenger, im Lift und in Pausen ist das GPS absichtlich gedrosselt. */
        const val GAP_IN_RUN = 10.0
        const val GAP_ELSEWHERE = 180.0

        /** Stand-Punkte tragen eine Höhenquelle, aber keine eigene GPS-Höhe. */
        fun isHeld(p: TrackPoint) = p.speed == 0.0 && p.gpsAltitude == null && p.altitudeSource != null
    }
}

/** Export eines ganzen Skitags für die eigene Auswertung (wie `DayExport.swift`: Excel, Python, GPX-Programme). */
enum class DayExport(val title: String, val mime: String) {
    POINTS("Trackpunkte (CSV)", "text/csv"),
    SEGMENTS("Abschnitte (CSV)", "text/csv"),
    GPX("Track (GPX)", "application/gpx+xml");

    fun fileName(date: Time): String {
        val day = DateTimeFormatter.ISO_LOCAL_DATE.format(Instant.ofEpochSecond(date.toLong()).atZone(java.time.ZoneId.systemDefault()))
        return when (this) {
            POINTS -> "Skitag_${day}_Punkte.csv"
            SEGMENTS -> "Skitag_${day}_Abschnitte.csv"
            GPX -> "Skitag_$day.gpx"
        }
    }

    fun data(points: List<TrackPoint>, segments: List<Segment>): ByteArray = when (this) {
        POINTS -> pointsCsv(points, segments)
        SEGMENTS -> segmentsCsv(segments)
        GPX -> gpx(points, segments)
    }.toByteArray()

    companion object {
        private fun iso(t: Time): String = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(java.time.ZoneOffset.UTC)
            .format(Instant.ofEpochMilli(Math.round(t * 1000)))

        private fun f(v: Double?, digits: Int): String = if (v == null || !v.isFinite()) "" else String.format(Locale.US, "%.${digits}f", v)

        private fun pointsCsv(points: List<TrackPoint>, segments: List<Segment>): String {
            val segment = IntArray(points.size)
            val kind = Array(points.size) { "" }
            val key = Array(points.size) { "" }
            segments.forEachIndexed { n, s ->
                if (s.endIndex >= points.size) return@forEachIndexed
                for (i in s.startIndex..s.endIndex) { segment[i] = n + 1; kind[i] = s.kind.raw }
                for (m in s.matches.orEmpty()) {
                    val lo = max(m.startIndex, s.startIndex)
                    for (i in lo..max(min(m.endIndex, s.endIndex), lo)) key[i] = m.key ?: ""
                }
            }
            val sb = StringBuilder("time,lat,lon,alt_m,speed_kmh,h_acc_m,alt_source,gps_alt_m,v_acc_m,lean_deg,radius_m,max_g,airtime_s,yaw_rate_rad_s,segment,kind,element\n")
            points.forEachIndexed { i, p ->
                val m = p.motion
                sb.append(listOf(
                    iso(p.timestamp), f(p.coordinate.latitude, 7), f(p.coordinate.longitude, 7), f(p.altitude, 1),
                    f(p.speed * 3.6, 2), f(p.horizontalAccuracy, 1), p.altitudeSource?.name?.lowercase() ?: "", f(p.gpsAltitude, 1), f(p.gpsVerticalAccuracy, 1),
                    f(m?.lean, 1), f(m?.radius, 1), f(m?.maxG, 2), f(m?.airtime, 2), f(m?.yawRate, 3),
                    if (segment[i] > 0) "${segment[i]}" else "", kind[i], key[i],
                ).joinToString(",")).append('\n')
            }
            return sb.toString()
        }

        private fun segmentsCsv(segments: List<Segment>): String {
            val sb = StringBuilder("segment,kind,start,end,duration_s,distance_m,ascent_m,descent_m,max_speed_kmh,avg_speed_kmh,start_alt_m,end_alt_m,points,elements\n")
            segments.forEachIndexed { n, s ->
                sb.append(listOf(
                    "${n + 1}", s.kind.raw, iso(s.start), iso(s.end), f(s.duration, 0), f(s.distance, 0),
                    f(s.ascent, 1), f(s.descent, 1), f(s.maxSpeed * 3.6, 1), f(s.averageSpeed * 3.6, 1), f(s.startAltitude, 1), f(s.endAltitude, 1),
                    "${s.pointCount}", s.matches.orEmpty().joinToString(";") { it.key ?: "-" },
                ).joinToString(",")).append('\n')
            }
            return sb.toString()
        }

        /** Eine Spur je Abfahrt bzw. Liftfahrt, damit andere Programme sie einzeln zeigen. */
        private fun gpx(points: List<TrackPoint>, segments: List<Segment>): String {
            val sb = StringBuilder("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"Skitracker\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n")
            segments.forEachIndexed { n, s ->
                if (s.endIndex >= points.size) return@forEachIndexed
                sb.append("<trk><name>${n + 1} ${s.kind.raw}</name><type>${s.kind.raw}</type><trkseg>\n")
                for (i in s.startIndex..s.endIndex) {
                    val p = points[i]
                    sb.append("<trkpt lat=\"${f(p.coordinate.latitude, 7)}\" lon=\"${f(p.coordinate.longitude, 7)}\"><ele>${f(p.altitude, 1)}</ele><time>${iso(p.timestamp)}</time></trkpt>\n")
                }
                sb.append("</trkseg></trk>\n")
            }
            return sb.append("</gpx>\n").toString()
        }
    }
}
