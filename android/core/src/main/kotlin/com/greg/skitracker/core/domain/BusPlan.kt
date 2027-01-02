package com.greg.skitracker.core.domain

import com.greg.skitracker.core.geo.GeoMath
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Busplan im Tal für einen Winter (`<id>.bus.json`, Format siehe `docs/formats.md`). Zeiten in Minuten ab Mitternacht, Ortszeit. */
@Serializable
data class BusPlan(
    val asOf: String,
    val source: String,
    val url: String,
    /** Erster und letzter Tag, für den der Plan gilt. */
    val start: String,
    val end: String,
    /** Haltestelle, an der man vom Berg kommt (Vorschlag). */
    val valley: String,
    val stops: List<Stop>,
    /** Je Verkehrstage-Kennung ein Zeichen pro Tag ab [start]: „1“ = fährt. */
    val services: Map<String, String>,
    val trips: List<Trip>,
) {
    @Serializable
    data class Stop(val name: String, val lat: Double? = null, val lon: Double? = null) {
        val point: GeoPoint? get() = if (lat != null && lon != null) GeoPoint(lat, lon) else null
    }

    /** [calls]: je Halt Nummer in [stops] und Minute. [exitOnly]: nach dem ersten Halt nur noch aussteigen. */
    @Serializable
    data class Trip(val line: String, val service: String, val calls: List<List<Int>>, val exitOnly: Boolean = false)

    data class Call(val stop: String, val minute: Int)

    /** Eine Fahrt vom gewählten Einstieg bis zum Ausstieg. */
    data class Journey(val line: String, val calls: List<Call>) {
        val departure: Int get() = calls.first().minute
        val arrival: Int get() = calls.last().minute
    }

    fun covers(date: LocalDate): Boolean = date >= LocalDate.parse(start) && date <= LocalDate.parse(end)

    /** Alle direkten Fahrten an diesem Tag, nach Abfahrt sortiert. */
    fun journeys(from: String, to: String, date: LocalDate): List<Journey> {
        val a = stops.indexOfFirst { it.name == from }
        val b = stops.indexOfFirst { it.name == to }
        if (a < 0 || b < 0 || !covers(date)) return emptyList()
        val day = ChronoUnit.DAYS.between(LocalDate.parse(start), date).toInt()
        return trips.mapNotNull { trip ->
            if (services[trip.service]?.getOrNull(day) != '1') return@mapNotNull null
            val i = trip.calls.indexOfFirst { it[0] == a }
            val j = trip.calls.indexOfFirst { it[0] == b }
            if (i < 0 || j <= i || (trip.exitOnly && i > 0)) return@mapNotNull null
            Journey(trip.line, trip.calls.subList(i, j + 1).map { Call(stops[it[0]].name, it[1]) })
        }.sortedWith(compareBy({ it.departure }, { it.arrival })).distinctBy { Triple(it.line, it.departure, it.arrival) }   // zwei Busse zur selben Minute = eine Zeile
    }

    /** Nächste Haltestelle zu einem Ort, höchstens [within] Meter entfernt. */
    fun nearestStop(point: GeoPoint, within: Double = 2000.0): Stop? =
        stops.mapNotNull { s -> s.point?.let { s to GeoMath.distance(point, it) } }.filter { it.second <= within }.minByOrNull { it.second }?.first

    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        fun parse(text: String): BusPlan = json.decodeFromString(serializer(), text)

        /** „07:05“ */
        fun clock(minute: Int): String = "%02d:%02d".format(java.util.Locale.ROOT, minute / 60 % 24, minute % 60)
    }
}
