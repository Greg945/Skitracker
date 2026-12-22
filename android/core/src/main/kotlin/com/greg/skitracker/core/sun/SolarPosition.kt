package com.greg.skitracker.core.sun

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.degrees
import com.greg.skitracker.core.geo.radians
import java.time.Instant
import java.time.ZoneId
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tan

/** Zeitraum in Unix-Sekunden (wie `DateInterval`). */
data class TimeSpan(val start: Time, val end: Time) {
    val duration: Double get() = end - start
    operator fun contains(t: Time) = t >= start && t <= end
}

/** Sonnenstand an einem Ort (Näherung des Astronomical Almanac, Fehler unter 0,05° zwischen 1950 und 2050), wie `SolarPosition.swift`. */
data class SolarPosition(
    /** Grad, 0 = Nord, 90 = Ost. */
    val azimuth: Double,
    /** Grad über dem ebenen Horizont, mit Lichtbrechung. */
    val elevation: Double,
) {
    companion object {
        fun of(date: Time, p: GeoPoint): SolarPosition {
            // Tage seit J2000.0 (1.1.2000, 12 Uhr UTC)
            val n = (date - 946_728_000) / 86_400
            val meanLongitude = 280.460 + 0.9856474 * n
            val anomaly = (357.528 + 0.9856003 * n).radians
            val ecliptic = (meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)).radians
            val obliquity = (23.439 - 0.0000004 * n).radians
            val rightAscension = atan2(cos(obliquity) * sin(ecliptic), cos(ecliptic))
            val declination = asin(sin(obliquity) * sin(ecliptic))
            val siderealDegrees = (18.697374558 + 24.06570982441908 * n) * 15 + p.longitude
            val hourAngle = (siderealDegrees % 360).radians - rightAscension
            val lat = p.latitude.radians
            val sinElevation = sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hourAngle)
            val trueElevation = asin(max(-1.0, min(1.0, sinElevation))).degrees
            val az = atan2(-sin(hourAngle), tan(declination) * cos(lat) - sin(lat) * cos(hourAngle)).degrees
            // Lichtbrechung nach Sæmundsson, nur nahe am Horizont von Bedeutung
            val refraction = if (trueElevation > -1) 1.02 / tan((trueElevation + 10.3 / (trueElevation + 5.11)).radians) / 60 else 0.0
            return SolarPosition((az + 360) % 360, trueElevation + refraction)
        }

        /** Kalendertag von `date` in dieser Zeitzone. */
        fun dayOf(date: Time, zone: ZoneId): TimeSpan {
            val d = Instant.ofEpochMilli((date * 1000).toLong()).atZone(zone).toLocalDate()
            return TimeSpan(d.atStartOfDay(zone).toEpochSecond().toDouble(), d.plusDays(1).atStartOfDay(zone).toEpochSecond().toDouble())
        }

        /**
         * Von Sonnenaufgang bis -untergang (ebener Horizont, auf 5 min genau) am Kalendertag von `date`;
         * null, wenn die Sonne an dem Tag nicht aufgeht.
         */
        fun daylight(date: Time, p: GeoPoint, zone: ZoneId): TimeSpan? {
            val day = dayOf(date, zone)
            val up = generateSequence(day.start) { it + 300 }.takeWhile { it < day.end }.filter { of(it, p).elevation > 0 }.toList()
            val first = up.firstOrNull() ?: return null
            val last = up.last()
            return if (last > first) TimeSpan(first, last) else null
        }
    }
}
