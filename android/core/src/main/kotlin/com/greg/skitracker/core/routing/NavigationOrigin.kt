package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath

/** Selbst gewählter Start einer Route (wie `NavigationOrigin.swift`). Ohne ihn gilt der eigene Standort. */
data class NavigationOrigin(val point: GeoPoint, val title: String)

/** Tal- bzw. Bergstation einer Bahn. */
enum class StationEnd { BOTTOM, TOP }

/** Tal- bzw. Bergstation einer Bahn. Bei mehreren Sektionen die unterste bzw. oberste. */
fun Resort.station(end: StationEnd, liftKey: String): GeoPoint? {
    val sections = lifts.filter { it.groupKey == liftKey && it.line.size >= 2 }
    return when (end) {
        StationEnd.BOTTOM -> sections.minByOrNull { it.bottomElevation ?: Double.POSITIVE_INFINITY }?.line?.first()
        StationEnd.TOP -> sections.maxByOrNull { it.topElevation ?: Double.NEGATIVE_INFINITY }?.line?.last()
    }
}

/** Oberster Punkt einer Piste, dort beginnt sie. */
fun Resort.topOfPiste(key: String): GeoPoint? {
    val ways = pistes.filter { it.groupKey == key && !it.isArea && it.line.isNotEmpty() }
    var best: GeoPoint? = null
    var bestElevation = Double.NEGATIVE_INFINITY
    for (way in ways) {
        val e = way.elevations ?: continue
        if (e.size != way.line.size) continue
        for (i in e.indices) if (e[i] > bestElevation) { bestElevation = e[i]; best = way.line[i] }
    }
    return best ?: ways.firstOrNull()?.line?.first()
}

/** Einstieg ins Netz zu einem frei gewählten Punkt. [key]: Piste oder Lift dort, null ohne Namen. */
data class NetworkEntry(val point: GeoPoint, val key: String?)

/** Weiter weg von jeder Piste gilt ein Tipp auf die Karte als daneben, m. */
const val ENTRY_RADIUS = 500.0

/** Nächste Piste oder Station zu einem frei gewählten Punkt; null, wenn dort nichts ist. */
fun SkiNetwork.entry(near: GeoPoint, within: Double = ENTRY_RADIUS): NetworkEntry? {
    for (radius in listOf(60.0, 200.0, within).filter { it <= within }) {
        val found = near(near, radius).map { it to GeoMath.distance(near, nodes[it].point) }.sortedBy { it.second }
        val first = found.firstOrNull() ?: continue
        // Der letzte Punkt einer Piste hat selbst keine Abfahrt mehr: Der Name kommt dann vom Nachbarn.
        val key = found.asSequence().takeWhile { it.second <= first.second + 40 }.mapNotNull { groupAt(it.first) }.firstOrNull()
        return NetworkEntry(nodes[first.first].point, key)
    }
    return null
}

private fun SkiNetwork.groupAt(node: Int): String? =
    edges[node].firstNotNullOfOrNull { edge ->
        when (val kind = edge.kind) {
            is SkiNetwork.EdgeKind.Piste -> kind.key
            is SkiNetwork.EdgeKind.Lift -> kind.key
            SkiNetwork.EdgeKind.Walk -> null
        }
    } ?: liftTops.entries.firstOrNull { node in it.value }?.key
