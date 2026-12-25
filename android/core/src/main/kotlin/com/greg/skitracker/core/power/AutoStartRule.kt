package com.greg.skitracker.core.power

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.routing.WayHome
import java.time.Instant
import java.time.ZoneId

/**
 * Wo und wann der Auto-Start auslöst (wie `AutoStartRule.swift`, iOS 4.15).
 *
 * Der Kreis um das ganze Skigebiet taugt dafür nicht: Wer im Ort übernachtet, verlässt ihn nie, und bei der Anreise liefe die
 * Aufzeichnung schon im Auto. Deshalb kleine Zonen, die man jeden Abend verlässt.
 */
data class AutoStartRule(
    /** Nur zu Zeiten, in denen man losfährt (Stunde, Ortszeit). */
    val hours: IntRange = 7..15,
    val zone: ZoneId = ZoneId.systemDefault(),
) {
    /** Höchstens einmal am Tag, und nicht, wenn heute schon ein Skitag aufgezeichnet wurde. */
    fun shouldTrigger(now: Time, lastTrigger: Time?, lastDayStart: Time?): Boolean {
        val today = date(now)
        if (Instant.ofEpochMilli((now * 1000).toLong()).atZone(zone).hour !in hours) return false
        return listOf(lastTrigger, lastDayStart).all { it == null || date(it) != today }
    }

    private fun date(t: Time) = Instant.ofEpochMilli((t * 1000).toLong()).atZone(zone).toLocalDate()

    companion object {
        const val STATION_RADIUS = 200.0
        const val HUB_RADIUS = 700.0
        /** So viele Liftstationen im Umkreis von [HUB_REACH] m machen einen Ort am Berg zum Drehkreuz. */
        const val HUB_STATIONS = 5
        const val HUB_REACH = 500.0
        const val HUB_DISTANCE = 2000.0
        /** Drehkreuze liegen mindestens so viel höher als die tiefste Talstation, m. */
        const val HUB_HEIGHT = 800.0

        /** Talstationen in den Orten und als zweite Chance die Drehkreuze am Berg (in Ischgl Idalp und Alp Trida). */
        fun zones(resort: Resort): List<ResortRegion> {
            val valley = WayHome.Base.entries.flatMap { WayHome.valleyStations(it, resort) }
            val out = valley.mapIndexed { i, p -> ResortRegion("${resort.id}.valley.$i", p, STATION_RADIUS) }.toMutableList()
            val lowest = resort.lifts.mapNotNull { it.bottomElevation }.minOrNull() ?: 0.0
            val ends = resort.lifts.flatMap { lift ->
                val a = lift.line.firstOrNull(); val b = lift.line.lastOrNull()
                val lo = lift.bottomElevation; val hi = lift.topElevation
                if (a == null || b == null || lo == null || hi == null) emptyList() else listOf(a to lo, b to hi)
            }
            val candidates = ends.filter { it.second >= lowest + HUB_HEIGHT }
                .map { end -> end.first to ends.count { GeoMath.distance(it.first, end.first) < HUB_REACH } }
                .filter { it.second >= HUB_STATIONS }
                .sortedByDescending { it.second }
            val hubs = mutableListOf<GeoPoint>()
            for ((p, _) in candidates) if (hubs.size < 4 && hubs.all { GeoMath.distance(it, p) > HUB_DISTANCE }) hubs += p
            out += hubs.mapIndexed { i, p -> ResortRegion("${resort.id}.hub.$i", p, HUB_RADIUS) }
            return out
        }
    }
}
