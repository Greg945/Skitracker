package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort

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
