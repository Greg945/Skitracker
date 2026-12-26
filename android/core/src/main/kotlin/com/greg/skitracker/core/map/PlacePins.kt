package com.greg.skitracker.core.map

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.matching.SpatialIndex
import kotlin.math.hypot

/**
 * Hütten und WCs als Schildchen auf der Karte (wie `PlacePins.swift`): wo sie stehen, wie groß sie sind und welches
 * angetippt wurde. Alle Maße in dp.
 */
data class PlacePins(val pins: List<Pin>) {
    /** [isBeside]: WC in oder neben einer Hütte, Schildchen rechts daneben, sonst lägen beide übereinander. */
    data class Pin(val place: ResortPlace, val isBeside: Boolean)

    /** Ort auf dem Bildschirm. */
    data class Spot(val x: Double, val y: Double)

    /** Das angetippte Schildchen, bei mehreren das nächste. */
    fun pick(tap: Spot, scale: Double, toScreen: (GeoPoint) -> Spot): ResortPlace? =
        pins.map { pin ->
            val c = center(pin, toScreen(pin.place.point), scale)
            pin.place to hypot(c.x - tap.x, c.y - tap.y)
        }.filter { it.second <= DIAMETER / 2 * scale + TAP_MARGIN }.minByOrNull { it.second }?.first

    companion object {
        /** Durchmesser bei voller Größe. */
        const val DIAMETER = 28.0
        /** Versatz nach rechts bei [Pin.isBeside], bei voller Größe. */
        const val SIDE_OFFSET = 30.0
        /** Bis zu diesem Abstand gehört ein WC zur Hütte, m. */
        const val SIDE_DISTANCE = 100.0
        /** Zugabe rund um das Schildchen beim Antippen. */
        const val TAP_MARGIN = 8.0
        /** Weiter herausgezoomt sind sie weg, sonst liegt das ganze Gebiet darunter. */
        const val MINIMUM_ZOOM = 9.5
        /** Kleine Schildchen in der Übersicht, volle Größe ab [FULL_ZOOM]. */
        const val SMALL_ZOOM = 10.0
        const val SMALL_SCALE = 0.6
        const val FULL_ZOOM = 13.0

        val NONE = PlacePins(emptyList())

        fun of(places: List<ResortPlace>): PlacePins {
            val huts = places.filter { it.kind == ResortPlace.Kind.HUT }
            return PlacePins(places.map { p ->
                Pin(p, p.kind == ResortPlace.Kind.TOILET && huts.any { GeoMath.distance(it.point, p.point) < SIDE_DISTANCE })
            })
        }

        fun scale(zoom: Double): Double =
            SMALL_SCALE + (1 - SMALL_SCALE) * ((zoom - SMALL_ZOOM) / (FULL_ZOOM - SMALL_ZOOM)).coerceIn(0.0, 1.0)

        /** Mitte des Schildchens; [at] ist der Ort auf dem Bildschirm. */
        fun center(pin: Pin, at: Spot, scale: Double) = Spot(at.x + if (pin.isBeside) SIDE_OFFSET * scale else 0.0, at.y)

        /** Name des Bildes in der Karte. */
        fun imageName(kind: ResortPlace.Kind, isBeside: Boolean, isSelected: Boolean) =
            "place-${kind.name.lowercase()}" + (if (isBeside) "-beside" else "") + if (isSelected) "-selected" else ""
    }
}

/** Was neben einer Hütte oder einem WC liegt, damit man den Ort im Gebiet einordnen kann. */
data class PlaceSurroundings(
    /** Nächste Piste mit Nummer. */
    val piste: Piste?,
    /** Nächster Lift (Tal- oder Bergstation). */
    val lift: Lift?,
) {
    companion object {
        const val PISTE_RADIUS = 200.0
        const val STATION_RADIUS = 400.0

        fun of(place: ResortPlace, resort: Resort): PlaceSurroundings {
            val numbered = resort.pistes.filter { !it.isArea && it.line.size >= 2 && !it.ref.isNullOrEmpty() }
            val piste = SpatialIndex(numbered.map { it.line }, 100.0).query(place.point, PISTE_RADIUS).minByOrNull { it.distance }?.let { numbered[it.line] }
            val lift = resort.lifts.filter { it.kind != LiftKind.MAGIC_CARPET && it.line.isNotEmpty() }
                .map { it to minOf(GeoMath.distance(it.line.first(), place.point), GeoMath.distance(it.line.last(), place.point)) }
                .filter { it.second < STATION_RADIUS }.minByOrNull { it.second }?.first
            return PlaceSurroundings(piste, lift)
        }
    }
}
