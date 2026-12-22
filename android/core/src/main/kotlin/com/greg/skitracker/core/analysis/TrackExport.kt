package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.fusion.SO3
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.PI
import kotlin.math.sqrt

/** Export einer Bahn als Datei (wie `TrackExport.swift`). */
interface TrackExporter {
    val fileExtension: String
    val title: String
    fun export(run: FusedRun, name: String): ByteArray
}

/** ISO 8601 mit Millisekunden (wie `ISO8601DateFormatter` mit `.withFractionalSeconds`). */
private fun isoMillis(t: Double): String =
    DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(java.time.ZoneOffset.UTC)
        .format(Instant.ofEpochMilli(Math.round(t * 1000)))

private fun f(v: Double, digits: Int) = String.format(Locale.US, "%.${digits}f", v)

/** CSV mit allen Werten je Messung (25 Hz), Spalten wie `trajectory.csv` der Python-Pipeline. */
object FusedRunCSVExporter : TrackExporter {
    override val fileExtension = "csv"
    override val title = "CSV"

    override fun export(run: FusedRun, name: String): ByteArray {
        val sb = StringBuilder("t,time,E,N,U,lat,lon,alt,vE,vN,vU,speed_kmh,speed_body_kmh,roll_deg,pitch_deg,yaw_deg,qx,qy,qz,qw,sig_E,sig_N,sig_U,f_lat,f_up\n")
        for (s in run.samples) {
            val c = run.coordinate(s)
            val e = SO3.euler(SO3.matrix(s.attitude))
            val speed = sqrt(s.vEast * s.vEast + s.vNorth * s.vNorth + s.vUp * s.vUp) * 3.6
            sb.append(
                listOf(
                    f(s.t, 3), isoMillis(run.date(s)), f(s.east, 3), f(s.north, 3), f(s.up, 3),
                    f(c.latitude, 8), f(c.longitude, 8), f(c.altitude, 2),
                    f(s.vEast, 3), f(s.vNorth, 3), f(s.vUp, 3), f(speed, 2), f(s.bodySpeed * 3.6, 2),
                    f(e.roll * 180 / PI, 2), f(e.pitch * 180 / PI, 2), f(e.yaw * 180 / PI, 2),
                    f(s.attitude.x, 5), f(s.attitude.y, 5), f(s.attitude.z, 5), f(s.attitude.w, 5),
                    f(s.sigmaEast, 2), f(s.sigmaNorth, 2), f(s.sigmaUp, 2),
                    s.imuForceLateral?.let { f(it, 3) } ?: "", s.imuForceUp?.let { f(it, 3) } ?: "",
                ).joinToString(","),
            ).append('\n')
        }
        return sb.toString().toByteArray()
    }
}

/** GPX 1.1 mit allen Punkten der fusionierten Bahn (Höhe, Zeit, Tempo als Erweiterung). */
object FusedRunGPXExporter : TrackExporter {
    override val fileExtension = "gpx"
    override val title = "GPX"

    override fun export(run: FusedRun, name: String): ByteArray {
        val sb = StringBuilder()
        sb.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
        sb.append("<gpx version=\"1.1\" creator=\"Skitracker\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n")
        sb.append("<trk><name>").append(escape(name)).append("</name><trkseg>\n")
        for (s in run.samples) {
            val c = run.coordinate(s)
            sb.append(String.format(Locale.US, "<trkpt lat=\"%.8f\" lon=\"%.8f\"><ele>%.2f</ele>", c.latitude, c.longitude, c.altitude))
            sb.append("<time>").append(isoMillis(run.date(s))).append("</time>")
            sb.append(String.format(Locale.US, "<extensions><speed>%.3f</speed></extensions></trkpt>\n", s.horizontalSpeed))
        }
        sb.append("</trkseg></trk>\n</gpx>\n")
        return sb.toString().toByteArray()
    }

    private fun escape(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
}
