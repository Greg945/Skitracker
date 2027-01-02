package com.greg.skitracker.core.map

import com.greg.skitracker.core.analysis.SpeedHeatmap
import com.greg.skitracker.core.analysis.SpeedScale
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import com.greg.skitracker.core.fusion.FusedRun

/** Wandelt Map/List/Zahl/Text in JSON (damit sich Kartenstile wie auf iOS als Wörterbuch schreiben lassen). */
fun json(value: Any?): JsonElement = when (value) {
    null -> JsonNull
    is JsonElement -> value
    is String -> JsonPrimitive(value)
    is Number -> JsonPrimitive(value)
    is Boolean -> JsonPrimitive(value)
    is Map<*, *> -> JsonObject(value.entries.associate { (k, v) -> k.toString() to json(v) })
    is List<*> -> JsonArray(value.map { json(it) })
    else -> error("Nicht als JSON darstellbar: $value")
}

/**
 * Kartenstil wie `MapStyle.swift`: Weltkarte, Alpenraum und Skigebiet (Basiskarte, Gelände) als PMTiles,
 * dazu Pisten, Lifte und Ebenen für einen Track. Pisten und Lifte stecken hier direkt als GeoJSON-Quellen im
 * Stil (iOS fügt sie zur Laufzeit hinzu; das Ergebnis ist dasselbe). Ohne `online` kein Netzzugriff.
 */
object MapStyle {
    val fonts = listOf("NotoSansRegular", "NotoSansMedium", "NotoSansItalic")
    const val ONLINE_TILE_JSON = "https://tiles.openfreemap.org/planet"
    const val ONLINE_ATTRIBUTION = "Online-Karte: OpenFreeMap © OpenMapTiles, Daten © OpenStreetMap-Mitwirkende"

    /** Quellen, die zur Laufzeit befüllt werden. */
    const val TRACK_SOURCE = "track"
    /** Das Ende der laufenden Aufnahme, siehe [MapTrack.split]. */
    const val TRACK_OPEN_SOURCE = "track-open"
    const val TRACK_POINTS_SOURCE = "track-points"
    const val ME_SOURCE = "me"
    /** Bild des Kegels für die Blickrichtung, zeigt nach oben; kommt aus der App. */
    const val ME_CONE_IMAGE = "me-cone"
    const val ROUTE_SOURCE = "route"
    const val SUN_SOURCE = "sun"
    const val FADED_SOURCE = "faded"
    const val HIGHLIGHT_SOURCE = "highlight"
    const val FRIENDS_SOURCE = "friends"
    const val PLACES_SOURCE = "places-pins"

    /**
     * Die graue Bergkarte des Skigebiets: ein Bild mit weichem Rand (`ios/Tools/make_hillshade.py`). Ein Bild und keine Kacheln, damit
     * sie ganz da ist oder gar nicht und außerhalb des Skigebiets nie auftaucht. [corners]: oben links, im Uhrzeigersinn, je [Länge, Breite].
     */
    data class Hillshade(val url: String, val corners: List<List<Double>>)

    /** Eine Offline-Basiskarte (Protomaps-Schema). `url` z. B. `file:///…/ischgl.basemap.pmtiles`. */
    data class Basemap(val id: String, val url: String, val minzoom: Double, val detailMaxzoom: Double?)

    /**
     * Vollständiger Stil. `world`, `alps`, `hillshade` dürfen fehlen. `glyphs`: Ordner-URL ohne Schrägstrich am Ende,
     * darin `<Schrift>/<Bereich>.pbf`.
     */
    fun build(
        resort: Resort?,
        resortBasemap: String?,
        world: String?,
        alps: String?,
        hillshade: Hillshade?,
        glyphs: String,
        online: Boolean,
    ): String {
        val basemaps = mutableListOf<Basemap>()
        if (world != null) basemaps += Basemap("world", world, 0.0, if (online) 7.0 else null)
        if (alps != null) basemaps += Basemap("alps", alps, 5.5, if (online) 9.0 else null)
        if (resortBasemap != null) basemaps += Basemap("basemap", resortBasemap, if (basemaps.isEmpty()) 0.0 else 8.0, null)
        val style = makeStyle(basemaps, if (online) ONLINE_TILE_JSON else null, hillshade, glyphs)
        @Suppress("UNCHECKED_CAST")
        val sources = style["sources"] as MutableMap<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val layers = style["layers"] as MutableList<Any?>
        if (resort != null) addResort(resort, sources, layers)
        addTrack(sources, layers)
        return json(style).toString()
    }

    fun makeStyle(basemaps: List<Basemap>, online: String?, hillshade: Hillshade?, glyphs: String): MutableMap<String, Any?> {
        val sources = mutableMapOf<String, Any?>()
        val layers = mutableListOf<Any?>(
            mapOf("id" to "background", "type" to "background", "paint" to mapOf("background-color" to "#f3f4fa")),
        )
        basemaps.forEachIndexed { i, b ->
            val source = mutableMapOf<String, Any?>("type" to "vector", "url" to "pmtiles://" + b.url)
            if (i == 0) source["attribution"] = "© OpenStreetMap, Protomaps"
            sources[b.id] = source
            if (b.id == "basemap" && online != null) {
                sources["online"] = mapOf("type" to "vector", "url" to online)
                layers.addAll(onlineLayers("online"))
            }
            layers.addAll(protomapsLayers(b, b.id == "basemap" && hillshade != null, isLowest = b == basemaps.first()))
        }
        if (hillshade != null) sources["hillshade"] = mapOf("type" to "image", "url" to hillshade.url, "coordinates" to hillshade.corners)
        return mutableMapOf(
            "version" to 8, "name" to "Skitracker", "glyphs" to "$glyphs/{fontstack}/{range}.pbf",
            "sources" to sources, "layers" to layers,
        )
    }

    private fun protomapsLayers(b: Basemap, hillshade: Boolean, isLowest: Boolean): List<Any?> {
        val src = b.id
        fun scoped(layer: Map<String, Any?>, detail: Boolean = false): Map<String, Any?> {
            val l = layer.toMutableMap()
            l["id"] = "$src-${layer["id"]}"
            l["source"] = src
            l["minzoom"] = maxOf(b.minzoom, (layer["minzoom"] as? Number)?.toDouble() ?: 0.0)
            if (detail && b.detailMaxzoom != null) {
                val own = (layer["maxzoom"] as? Number)?.toDouble()
                l["maxzoom"] = if (own != null) minOf(own, b.detailMaxzoom) else b.detailMaxzoom
            }
            // Grobe Straßen und Grenzen lägen sonst sichtbar neben den genauen des Skigebiets.
            if (detail && b.detailMaxzoom == null && src != "basemap" && layer["type"] == "line") l["maxzoom"] = 10
            return l
        }
        val layers = mutableListOf<Any?>()
        layers.addAll(listOfNotNull(
            // Das Skigebiets-Paket hat keine Wälder: Eine eigene Grundfläche wäre ein weißes Rechteck in der Karte darunter.
            if (src == "basemap" && !isLowest) null else fill("earth", "earth", "#f6f7fb"),
            fill("landcover-forest", "landcover", "#c9dfc5", filter = listOf("==", listOf("get", "kind"), "forest")),
            fill("landcover-scrub", "landcover", "#dde9d4",
                filter = listOf("in", listOf("get", "kind"), listOf("literal", listOf("scrub", "grassland")))),
            fill("landcover-glacier", "landcover", "#eef6fb", filter = listOf("==", listOf("get", "kind"), "glacier")),
            fill("landcover-barren", "landcover", "#ebe8e3", filter = listOf("==", listOf("get", "kind"), "barren")),
            fill("landuse", "landuse", "#ece9e4", opacity = 0.6,
                filter = listOf("in", listOf("get", "kind"), listOf("literal", listOf("residential", "commercial", "industrial", "school", "hospital")))),
        ).map { scoped(it) })
        // Weit herausgezoomt wäre das Bild nur noch ein grauer Fleck.
        if (hillshade) layers += mapOf(
            "id" to "hillshade", "type" to "raster", "source" to "hillshade", "minzoom" to 8,
            "paint" to mapOf("raster-opacity" to listOf("interpolate", listOf("linear"), listOf("zoom"), 8, 0, 9.5, 1), "raster-fade-duration" to 0),
        )
        // Flüsse sind Linien: als Fläche gefüllt ergäben sie breite blaue Keile.
        layers += scoped(fill("water", "water", "#a7cbe8", filter = listOf("==", listOf("geometry-type"), "Polygon")))
        layers += scoped(line("rivers", source = "water", filter = listOf("==", listOf("geometry-type"), "LineString"),
            color = "#a7cbe8", width = listOf("interpolate", listOf("linear"), listOf("zoom"), 8, 0.5, 11, 1, 16, 4)), detail = true)
        layers += scoped(fill("buildings", "buildings", "#d6d2cc", minzoom = 14.0))
        val halo = { color: String, width: Double ->
            mapOf("text-color" to color, "text-halo-color" to "#ffffff", "text-halo-width" to width)
        }
        val details = listOf(
            line("roads-minor", filter = listOf("in", listOf("get", "kind"), listOf("literal", listOf("minor_road", "other", "path"))),
                color = "#ffffff", width = listOf("interpolate", listOf("linear"), listOf("zoom"), 12, 0.5, 16, 3), minzoom = 12.0),
            line("roads-major", filter = listOf("in", listOf("get", "kind"), listOf("literal", listOf("highway", "major_road"))),
                color = "#f7e7b5", width = listOf("interpolate", listOf("linear"), listOf("zoom"), 5, 0.5, 9, 1, 16, 6)),
            line("boundaries", source = "boundaries", filter = listOf("<=", listOf("get", "kind_detail"), 2),
                color = "#9a8fb3", width = 1.2, dash = listOf(3, 2)),
            mapOf(
                "id" to "peaks", "type" to "symbol", "source-layer" to "pois", "minzoom" to 11,
                "filter" to listOf("==", listOf("get", "kind"), "peak"),
                "layout" to mapOf(
                    "text-field" to listOf(
                        "case", listOf("has", "elevation"),
                        listOf("concat", "▲ ", listOf("get", "name"), "\n",
                            listOf("to-string", listOf("round", listOf("get", "elevation"))), " m"),
                        listOf("concat", "▲ ", listOf("get", "name")),
                    ),
                    "text-font" to listOf("literal", listOf("NotoSansItalic")), "text-size" to 11,
                ),
                "paint" to halo("#4b4f57", 1.2),
            ),
            mapOf(
                "id" to "places", "type" to "symbol", "source-layer" to "places",
                "filter" to listOf("in", listOf("get", "kind"), listOf("literal", listOf("locality", "neighbourhood", "macrohood"))),
                "layout" to mapOf(
                    "text-field" to listOf("coalesce", listOf("get", "name:de"), listOf("get", "name")),
                    "text-font" to listOf("literal", listOf("NotoSansMedium")), "text-size" to 13,
                ),
                "paint" to halo("#30343b", 1.5),
            ),
            mapOf(
                "id" to "countries", "type" to "symbol", "source-layer" to "places", "maxzoom" to 7,
                "filter" to listOf("in", listOf("get", "kind"), listOf("literal", listOf("country", "region"))),
                "layout" to mapOf(
                    "text-field" to listOf("coalesce", listOf("get", "name:de"), listOf("get", "name")),
                    "text-font" to listOf("literal", listOf("NotoSansMedium")),
                    "text-size" to listOf("match", listOf("get", "kind"), "country", 13, 10),
                ),
                "paint" to halo("#5f6470", 1.5),
            ),
        )
        layers.addAll(details.map { scoped(it, detail = true) })
        return layers
    }

    private fun onlineLayers(source: String): List<Any?> {
        fun layer(
            id: String, type: String, sourceLayer: String, minzoom: Double = 6.0, filter: Any? = null,
            paint: Map<String, Any?>, layout: Map<String, Any?>? = null,
        ): Map<String, Any?> {
            val l = mutableMapOf<String, Any?>(
                "id" to "online-$id", "type" to type, "source" to source, "source-layer" to sourceLayer,
                "minzoom" to minzoom, "paint" to paint,
            )
            if (filter != null) l["filter"] = filter
            if (layout != null) l["layout"] = layout
            return l
        }
        val name = listOf("coalesce", listOf("get", "name:de"), listOf("get", "name"))
        val roundLine = mapOf("line-cap" to "round", "line-join" to "round")
        fun cls(vararg v: String) = listOf("in", listOf("get", "class"), listOf("literal", v.toList()))
        return listOf(
            layer("wood", "fill", "landcover", filter = listOf("==", listOf("get", "class"), "wood"), paint = mapOf("fill-color" to "#c9dfc5")),
            layer("grass", "fill", "landcover", filter = cls("grass", "farmland"), paint = mapOf("fill-color" to "#dde9d4", "fill-opacity" to 0.6)),
            layer("ice", "fill", "landcover", filter = listOf("==", listOf("get", "class"), "ice"), paint = mapOf("fill-color" to "#eef6fb")),
            layer("rock", "fill", "landcover", filter = cls("rock", "sand"), paint = mapOf("fill-color" to "#ebe8e3")),
            layer("landuse", "fill", "landuse", minzoom = 10.0, paint = mapOf("fill-color" to "#ece9e4", "fill-opacity" to 0.6)),
            layer("water", "fill", "water", paint = mapOf("fill-color" to "#a7cbe8")),
            layer("waterway", "line", "waterway", minzoom = 10.0,
                paint = mapOf("line-color" to "#a7cbe8", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 10, 0.5, 16, 3))),
            layer("buildings", "fill", "building", minzoom = 14.0, paint = mapOf("fill-color" to "#d6d2cc")),
            layer("roads-minor", "line", "transportation", minzoom = 12.0, filter = cls("minor", "service", "track", "path", "tertiary"),
                paint = mapOf("line-color" to "#ffffff", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 12, 0.5, 16, 3)),
                layout = roundLine),
            layer("roads-major", "line", "transportation", filter = cls("motorway", "trunk", "primary", "secondary"),
                paint = mapOf("line-color" to "#f7e7b5", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 6, 0.5, 9, 1, 16, 6)),
                layout = roundLine),
            layer("rail", "line", "transportation", minzoom = 9.0, filter = listOf("==", listOf("get", "class"), "rail"),
                paint = mapOf("line-color" to "#b9b4ad", "line-width" to 1, "line-dasharray" to listOf(3, 2))),
            layer("boundaries", "line", "boundary", filter = listOf("<=", listOf("get", "admin_level"), 2),
                paint = mapOf("line-color" to "#9a8fb3", "line-width" to 1.2, "line-dasharray" to listOf(3, 2))),
            layer("peaks", "symbol", "mountain_peak", minzoom = 11.0,
                paint = mapOf("text-color" to "#4b4f57", "text-halo-color" to "#ffffff", "text-halo-width" to 1.2),
                layout = mapOf(
                    "text-field" to listOf("case", listOf("has", "ele"),
                        listOf("concat", "▲ ", listOf("get", "name"), "\n", listOf("to-string", listOf("get", "ele")), " m"),
                        listOf("concat", "▲ ", listOf("get", "name"))),
                    "text-font" to listOf("literal", listOf("NotoSansItalic")), "text-size" to 11,
                )),
            layer("streets", "symbol", "transportation_name", minzoom = 14.0,
                paint = mapOf("text-color" to "#5f6470", "text-halo-color" to "#ffffff", "text-halo-width" to 1.2),
                layout = mapOf("text-field" to name, "symbol-placement" to "line",
                    "text-font" to listOf("literal", listOf("NotoSansRegular")), "text-size" to 11)),
            layer("places", "symbol", "place", filter = cls("city", "town", "village", "hamlet", "suburb"),
                paint = mapOf("text-color" to "#30343b", "text-halo-color" to "#ffffff", "text-halo-width" to 1.5),
                layout = mapOf("text-field" to name, "text-font" to listOf("literal", listOf("NotoSansMedium")),
                    "text-size" to listOf("match", listOf("get", "class"), "city", 15, "town", 13, 12))),
        )
    }

    private fun fill(id: String, layer: String, color: String, filter: Any? = null, opacity: Double = 1.0, minzoom: Double = 0.0): Map<String, Any?> {
        val l = mutableMapOf<String, Any?>(
            "id" to id, "type" to "fill", "source" to "basemap", "source-layer" to layer, "minzoom" to minzoom,
            "paint" to mapOf("fill-color" to color, "fill-opacity" to opacity),
        )
        if (filter != null) l["filter"] = filter
        return l
    }

    private fun line(id: String, source: String = "roads", filter: Any, color: String, width: Any, dash: List<Number>? = null, minzoom: Double = 0.0): Map<String, Any?> {
        val paint = mutableMapOf<String, Any?>("line-color" to color, "line-width" to width)
        if (dash != null) paint["line-dasharray"] = dash
        return mapOf(
            "id" to id, "type" to "line", "source" to "basemap", "source-layer" to source, "minzoom" to minzoom,
            "filter" to filter, "paint" to paint, "layout" to mapOf("line-cap" to "round", "line-join" to "round"),
        )
    }

    // Pisten und Lifte

    fun pisteColor(d: PisteDifficulty): String = when (d) {
        PisteDifficulty.NOVICE, PisteDifficulty.EASY -> "#2a6fdb"
        PisteDifficulty.INTERMEDIATE -> "#d92a2a"
        PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT -> "#1b1b1b"
        PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> "#e8890c"
        PisteDifficulty.UNKNOWN -> "#7d7d7d"
    }

    private fun colorGroup(d: PisteDifficulty): String = when (d) {
        PisteDifficulty.NOVICE, PisteDifficulty.EASY -> "blue"
        PisteDifficulty.INTERMEDIATE -> "red"
        PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT -> "black"
        PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> "freeride"
        PisteDifficulty.UNKNOWN -> "other"
    }

    private fun coords(line: List<GeoPoint>) = line.map { listOf(it.longitude, it.latitude) }

    private fun featureCollection(features: List<Any?>) = mapOf("type" to "FeatureCollection", "features" to features)

    private fun lineFeature(line: List<GeoPoint>, props: Map<String, Any?>) = mapOf(
        "type" to "Feature", "properties" to props,
        "geometry" to mapOf("type" to "LineString", "coordinates" to coords(line)),
    )

    private fun addResort(resort: Resort, sources: MutableMap<String, Any?>, layers: MutableList<Any?>) {
        // Pisten nach Farbe und Strichart auf eigene Quellen verteilen: jede Ebene hat nur konstante Werte
        // (datengetriebenes line-dasharray lässt MapLibre nicht zu).
        data class Bucket(val color: String, val lines: MutableList<Any?> = mutableListOf(), val areas: MutableList<Any?> = mutableListOf())
        val buckets = linkedMapOf<String, Bucket>()
        for (p in resort.pistes) {
            if (p.line.size < 2) continue
            val props = mapOf("id" to p.id, "ref" to (p.ref ?: ""))
            val dash = when {
                p.isArea -> "solid"
                p.difficulty == PisteDifficulty.FREERIDE || p.difficulty == PisteDifficulty.EXTREME -> "freeride"
                p.isConnection -> "connection"
                else -> "solid"
            }
            val key = colorGroup(p.difficulty) + "-" + dash
            val bucket = buckets.getOrPut(key) { Bucket(pisteColor(p.difficulty)) }
            if (p.isArea) {
                if (p.line.size < 3) continue
                val ring = if (p.line.first() == p.line.last()) p.line else p.line + p.line.first()
                bucket.areas += mapOf(
                    "type" to "Feature", "properties" to props,
                    "geometry" to mapOf("type" to "Polygon", "coordinates" to listOf(coords(ring))),
                )
            } else {
                bucket.lines += lineFeature(p.line, props)
            }
        }
        sources["lifts"] = mapOf("type" to "geojson", "data" to featureCollection(resort.lifts.filter { it.line.size >= 2 }.map { l ->
            lineFeature(l.line, mapOf("id" to l.id, "name" to (l.name ?: ""), "ref" to (l.ref ?: ""), "kind" to l.kind.raw))
        }))
        val runWidth = listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 1.2, 15, 3.5, 17, 6)
        val areaLayers = mutableListOf<Any?>()
        val lineLayers = mutableListOf<Any?>()
        val labelLayers = mutableListOf<Any?>()
        for ((key, bucket) in buckets) {
            if (bucket.areas.isNotEmpty()) {
                sources["run-areas-$key"] = mapOf("type" to "geojson", "data" to featureCollection(bucket.areas))
                areaLayers += mapOf(
                    "id" to "run-areas-$key", "type" to "fill", "source" to "run-areas-$key",
                    "paint" to mapOf("fill-color" to bucket.color, "fill-opacity" to 0.12),
                )
            }
            if (bucket.lines.isEmpty()) continue
            sources["runs-$key"] = mapOf("type" to "geojson", "data" to featureCollection(bucket.lines))
            val paint = mutableMapOf<String, Any?>("line-color" to bucket.color, "line-width" to runWidth)
            val layout = mutableMapOf<String, Any?>("line-join" to "round")
            when {
                key.endsWith("freeride") -> paint["line-dasharray"] = listOf(2, 1.5)
                key.endsWith("connection") -> paint["line-dasharray"] = listOf(1, 1)
                else -> layout["line-cap"] = "round"
            }
            lineLayers += mapOf("id" to "runs-line-$key", "type" to "line", "source" to "runs-$key", "paint" to paint, "layout" to layout)
            labelLayers += mapOf(
                "id" to "runs-label-$key", "type" to "symbol", "source" to "runs-$key", "minzoom" to 12.5,
                "layout" to mapOf(
                    "text-field" to listOf("get", "ref"), "text-font" to listOf("NotoSansMedium"), "text-size" to 11,
                    "symbol-placement" to "line", "symbol-spacing" to 250,
                ),
                "paint" to mapOf("text-color" to "#ffffff", "text-halo-color" to bucket.color, "text-halo-width" to 2.5),
            )
        }
        layers.addAll(areaLayers)
        // Sonne auf den Pisten: breiter hellblauer Strich unter den Pistenlinien
        sources[SUN_SOURCE] = mapOf("type" to "geojson", "data" to mapOf("type" to "FeatureCollection", "features" to emptyList<Any>()))
        layers += mapOf(
            "id" to "sun-line", "type" to "line", "source" to SUN_SOURCE,
            "layout" to mapOf("line-cap" to "round", "line-join" to "round"),
            "paint" to mapOf("line-color" to "#7FB8DE", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 5, 15, 14, 17, 22)),
        )
        layers.addAll(lineLayers)
        layers += mapOf(
            "id" to "lifts-casing", "type" to "line", "source" to "lifts",
            "paint" to mapOf("line-color" to "#ffffff", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 3, 16, 6)),
        )
        layers += mapOf(
            "id" to "lifts-line", "type" to "line", "source" to "lifts",
            "paint" to mapOf("line-color" to "#1a1a1a", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 1.2, 16, 2.5)),
        )
        // Heller Strich über den Linien: Geschlossenes tritt zurück, die Nummern bleiben lesbar.
        sources[FADED_SOURCE] = mapOf("type" to "geojson", "data" to mapOf("type" to "FeatureCollection", "features" to emptyList<Any>()))
        layers += mapOf(
            "id" to "faded-line", "type" to "line", "source" to FADED_SOURCE,
            "layout" to mapOf("line-cap" to "round", "line-join" to "round"),
            "paint" to mapOf("line-color" to "#ffffff", "line-opacity" to 0.78, "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 3, 15, 5.5, 17, 9)),
        )
        // Angetippte Piste: dick in ihrer Farbe mit weißem Saum und Tinte-Rand, hebt sich von jeder Pistenfarbe ab. Die Nummern liegen darüber.
        sources[HIGHLIGHT_SOURCE] = mapOf("type" to "geojson", "data" to mapOf("type" to "FeatureCollection", "features" to emptyList<Any>()))
        for ((id, color, widths) in listOf(
            Triple("highlight-outline", "#14284F", listOf(9, 15, 20)), Triple("highlight-casing", "#ffffff", listOf(6.5, 12, 17)),
            Triple("highlight-line", listOf("get", "color"), listOf(3.5, 7, 11)),
        )) layers += mapOf(
            "id" to id, "type" to "line", "source" to HIGHLIGHT_SOURCE,
            "layout" to mapOf("line-cap" to "round", "line-join" to "round"),
            "paint" to mapOf("line-color" to color, "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, widths[0], 15, widths[1], 17, widths[2])),
        )
        layers.addAll(labelLayers)
        layers += mapOf(
            "id" to "lifts-label", "type" to "symbol", "source" to "lifts", "minzoom" to 12,
            "layout" to mapOf(
                "text-field" to listOf("concat", listOf("get", "ref"), " ", listOf("get", "name")),
                "text-font" to listOf("NotoSansRegular"), "text-size" to 11, "symbol-placement" to "line-center",
                "text-offset" to listOf(0, -0.8),
            ),
            "paint" to mapOf("text-color" to "#1a1a1a", "text-halo-color" to "#ffffff", "text-halo-width" to 1.5),
        )
    }

    // Track

    private val emptyCollection = featureCollection(emptyList())

    private fun addTrack(sources: MutableMap<String, Any?>, layers: MutableList<Any?>) {
        sources[TRACK_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        sources[TRACK_OPEN_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        sources[TRACK_POINTS_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        sources[ME_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        val dimOpacity = listOf("case", listOf("get", "dim"), 0.3, 1)
        val trackSources = listOf(TRACK_SOURCE to "", TRACK_OPEN_SOURCE to "-open")
        for ((source, suffix) in trackSources) layers += mapOf(
            "id" to "track-casing$suffix", "type" to "line", "source" to source,
            "filter" to listOf("in", listOf("get", "kind"), listOf("literal", listOf("run", "heat"))),
            "paint" to mapOf(
                // Die eigene Spur ist rot wie eine rote Piste, ihr nachtblauer Rand unterscheidet sie.
                "line-color" to listOf("match", listOf("get", "kind"), "run", "#14284F", "#ffffff"), "line-opacity" to dimOpacity,
                "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 4.5, 16, 10),
            ),
        )
        val heat = mutableListOf<Any?>("interpolate", listOf("linear"), listOf("get", "kmh"))
        for (s in SpeedScale.stops) { heat += s.kmh; heat += s.hex }
        val color = listOf("match", listOf("get", "kind"), "heat", heat, "run", "#D42A34", "lift", "#14284F", "#1C5247")
        val width = listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 2, 16, 5)
        for ((source, suffix) in trackSources) for ((id, isLift) in listOf("track-line" to false, "track-line-lift" to true)) {
            val paint = mutableMapOf<String, Any?>("line-color" to color, "line-width" to width, "line-opacity" to dimOpacity)
            if (isLift) paint["line-dasharray"] = listOf(1, 1.5)
            layers += mapOf(
                "id" to id + suffix, "type" to "line", "source" to source,
                "filter" to if (isLift) listOf("==", listOf("get", "kind"), "lift") else listOf("!=", listOf("get", "kind"), "lift"),
                "paint" to paint,
                "layout" to mapOf("line-cap" to if (isLift) "butt" else "round", "line-join" to "round"),
            )
        }
        layers += mapOf(
            "id" to "track-points-circle", "type" to "circle", "source" to TRACK_POINTS_SOURCE,
            "paint" to mapOf(
                "circle-radius" to listOf("match", listOf("get", "role"), "cursor", 7, "jump", 8, 6),
                "circle-color" to listOf("match", listOf("get", "role"), "cursor", "#D42A34", "jump", "#A9CBE0", "#14284F"),
                "circle-stroke-color" to listOf("match", listOf("get", "role"), "jump", "#14284F", "#ffffff"), "circle-stroke-width" to 2.5,
            ),
        )
        // Sprünge: eigene Ebene ohne Überlappung, sonst sind viele Sprünge an einer Stelle unlesbar (der Punkt bleibt).
        for ((id, isJump) in listOf("track-points-jump-label" to true, "track-points-label" to false)) layers += mapOf(
            "id" to id, "type" to "symbol", "source" to TRACK_POINTS_SOURCE,
            "filter" to listOf(if (isJump) "==" else "!=", listOf("get", "role"), "jump"),
            "layout" to mapOf(
                "text-field" to listOf("get", "label"), "text-font" to listOf("NotoSansMedium"), "text-size" to 12,
                "text-offset" to listOf(0, -1.4), "text-allow-overlap" to !isJump,
            ),
            "paint" to mapOf("text-halo-color" to "#ffffff", "text-halo-width" to 2),
        )
        // Route (Navigation): Eisblau mit Tinte-Rand; Freunde: Kreis in ihrer Farbe mit Anfangsbuchstabe und Name.
        sources[ROUTE_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        sources[FRIENDS_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        val round = mapOf("line-cap" to "round", "line-join" to "round")
        layers += mapOf(
            "id" to "route-casing", "type" to "line", "source" to ROUTE_SOURCE, "layout" to round,
            "paint" to mapOf("line-color" to "#14284F", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 6, 16, 12)),
        )
        layers += mapOf(
            "id" to "route-line", "type" to "line", "source" to ROUTE_SOURCE, "layout" to round,
            "paint" to mapOf("line-color" to "#A9CBE0", "line-width" to listOf("interpolate", listOf("linear"), listOf("zoom"), 11, 3.5, 16, 8)),
        )
        // Hütten und WCs als Schildchen, die Bilder dazu kommen aus der App ([PlacePins.imageName]).
        sources[PLACES_SOURCE] = mapOf("type" to "geojson", "data" to emptyCollection)
        layers += mapOf(
            "id" to "places-pin", "type" to "symbol", "source" to PLACES_SOURCE, "minzoom" to PlacePins.MINIMUM_ZOOM,
            "layout" to mapOf(
                "icon-image" to listOf("get", "icon"),
                "icon-size" to listOf("interpolate", listOf("linear"), listOf("zoom"), PlacePins.SMALL_ZOOM, PlacePins.SMALL_SCALE, PlacePins.FULL_ZOOM, 1),
                // Eingeschaltet heißt: alle sind da, auch wenn sie sich in der Übersicht berühren.
                "icon-allow-overlap" to true,
            ),
        )
        // Namen erst beim Hineinzoomen und nur, wo Platz ist.
        layers += mapOf(
            "id" to "places-name", "type" to "symbol", "source" to PLACES_SOURCE, "minzoom" to 12.5,
            "layout" to mapOf(
                "text-field" to listOf("get", "name"), "text-font" to listOf("NotoSansMedium"), "text-size" to 12,
                "text-anchor" to "top", "text-offset" to listOf(0, 1.35),
            ),
            "paint" to mapOf("text-color" to "#1C5247", "text-halo-color" to "#ffffff", "text-halo-width" to 2),
        )
        layers += mapOf(
            "id" to "friends-circle", "type" to "circle", "source" to FRIENDS_SOURCE,
            "paint" to mapOf("circle-radius" to 13, "circle-color" to listOf("get", "color"), "circle-stroke-color" to "#ffffff", "circle-stroke-width" to 3),
        )
        layers += mapOf(
            "id" to "friends-initial", "type" to "symbol", "source" to FRIENDS_SOURCE,
            "layout" to mapOf(
                "text-field" to listOf("get", "initial"), "text-font" to listOf("NotoSansMedium"), "text-size" to 14,
                "text-allow-overlap" to true, "text-ignore-placement" to true,
            ),
            "paint" to mapOf("text-color" to "#ffffff"),
        )
        layers += mapOf(
            "id" to "friends-label", "type" to "symbol", "source" to FRIENDS_SOURCE,
            "layout" to mapOf(
                "text-field" to listOf("get", "label"), "text-font" to listOf("NotoSansMedium"), "text-size" to 12,
                "text-offset" to listOf(0, 1.9), "text-anchor" to "top", "text-allow-overlap" to true,
            ),
            "paint" to mapOf("text-color" to "#14284F", "text-halo-color" to "#ffffff", "text-halo-width" to 2),
        )
        // Eigener Standort (blauer Punkt mit Genauigkeitskreis); Android zeichnet ihn selbst, ohne LocationComponent.
        layers += mapOf(
            "id" to "me-accuracy", "type" to "circle", "source" to ME_SOURCE,
            "paint" to mapOf(
                "circle-radius" to listOf("interpolate", listOf("exponential", 2), listOf("zoom"), 10, 2, 18, 160),
                "circle-color" to "#1c7ed6", "circle-opacity" to 0.12,
            ),
        )
        layers += mapOf(
            "id" to "me-heading", "type" to "symbol", "source" to ME_SOURCE, "filter" to listOf("has", "heading"),
            "layout" to mapOf(
                "icon-image" to ME_CONE_IMAGE, "icon-rotate" to listOf("get", "heading"), "icon-rotation-alignment" to "map",
                "icon-allow-overlap" to true, "icon-ignore-placement" to true,
            ),
        )
        layers += mapOf(
            "id" to "me-dot", "type" to "circle", "source" to ME_SOURCE,
            "paint" to mapOf(
                "circle-radius" to 7, "circle-color" to "#1c7ed6",
                "circle-stroke-color" to "#ffffff", "circle-stroke-width" to 3,
            ),
        )
    }
}

/** Ein Track für die Karte (wie `MapTrack` in `ResortMapView.swift`): Punkte, Abschnitte, Hervorhebung, Heatmap. */
data class MapTrack(
    val points: List<TrackPoint>,
    val segments: List<Segment>,
    val revision: Int = 0,
    val highlight: IntRange? = null,
    val heatmap: Boolean = false,
    /** Was die Farbe zeigt. Bei [Coloring.LEAN] steht im Tempo-Feld die Kurvenlage, umgerechnet auf die Tempo-Skala. */
    val coloring: Coloring = Coloring.SPEED,
    /** Höchstgeschwindigkeit aus der Auswertung, damit die Karte dieselbe Zahl nennt wie die Werte darunter. Ohne
     *  [highlight] (ganzer Tag): Spitze des Tages, die Karte markiert dann nur diese Stelle (wie iOS 4.6). */
    val topSpeed: Double? = null,
    /** Sprünge, wenn sie nicht in den Punkten stehen (die fusionierte Bahn hat keine Bewegungsdaten); null = aus den Punkten. */
    val jumps: List<JumpMark>? = null,
    /** Laufende Aufnahme: Es kommen nur Punkte dazu, die alten bleiben, wie sie sind. */
    val isLive: Boolean = false,
) {
    enum class Coloring { SPEED, LEAN }

    /** Ein Sprung auf der Karte: Ort der Landung und Flugzeit. */
    data class JumpMark(val coordinate: GeoPoint, val airtime: Double)

    /** Beschriftung des markierten Punkts (schnellster bzw. stärkste Kurvenlage). */
    fun label(index: Int): String = when (coloring) {
        Coloring.SPEED -> speedLabel(topSpeed ?: SpeedHeatmap.held(points, index))
        Coloring.LEAN -> "${(points[index].speed / (SpeedScale.maxKmh / 3.6) * LEAN_SCALE_MAX).roundToInt()}°"
    }

    data class Part(val range: IntRange, val kind: SegmentKind, val dim: Boolean)
    data class Parts(
        val segments: List<Part> = emptyList(),
        val heat: List<SpeedHeatmap.Piece> = emptyList(),
        val fastest: Int? = null,
        /** Sprünge der gezeigten Abfahrt; auf der Karte des ganzen Tages keine (Gregs Wunsch). */
        val jumps: List<JumpMark> = emptyList(),
    )

    fun parts(): Parts {
        if (points.size < 2) return Parts()
        val segs = segments.ifEmpty { listOf(Segment(SegmentKind.OTHER, 0.0, 0.0, 0, points.size - 1)) }
        val heatRange = if (heatmap) highlight else null
        val out = mutableListOf<Part>()
        for (s in segs) {
            val lo = s.startIndex
            val hi = minOf(s.endIndex + 1, points.size - 1)
            if (hi <= lo) continue
            if (heatRange != null && s.startIndex in heatRange && s.endIndex in heatRange) continue
            val dim = highlight?.let { h -> h.last < lo || h.first > hi } ?: false
            out += Part(lo..hi, s.kind, dim)
        }
        if (heatRange == null) {
            val top = topSpeed?.takeIf { highlight == null && it > 0 }?.let { SpeedHeatmap.indexOfTopSpeed(it, points) }
            return Parts(out, fastest = top)
        }
        val r = heatRange.first..minOf(heatRange.last + 1, points.size - 1)
        return Parts(
            segments = out,
            heat = SpeedHeatmap.pieces(points, r),
            fastest = SpeedHeatmap.fastestIndex(points, heatRange),
            // Ein Punkt trägt die Flugzeit seit dem vorigen: Die Landung am Ende der Abfahrt steht im Punkt danach (in r).
            jumps = jumps ?: r.mapNotNull { i ->
                points.getOrNull(i)?.let { p -> p.motion?.airtime?.takeIf { it > 0 }?.let { JumpMark(p.coordinate, it) } }
            },
        )
    }

    /**
     * Während der Aufnahme: fertige Stücke, die auf der Karte stehen bleiben, und das Ende, das alle paar Sekunden neu kommt.
     * Sonst müsste die Karte am Nachmittag jedes Mal den ganzen Tag neu aufbauen.
     */
    fun split(parts: Parts): Pair<List<Part>, List<Part>> =
        if (!isLive || highlight != null) parts.segments to emptyList()
        else parts.segments.dropLast(OPEN_PARTS) to parts.segments.takeLast(OPEN_PARTS)

    /** GeoJSON für die Quelle [MapStyle.TRACK_SOURCE] (bzw. [MapStyle.TRACK_OPEN_SOURCE]). */
    fun lineGeoJson(parts: Parts = parts()): String {
        fun line(r: IntRange) = mapOf(
            "type" to "LineString",
            "coordinates" to points.subList(r.first, r.last + 1).map { listOf(it.coordinate.longitude, it.coordinate.latitude) },
        )
        val features = parts.segments.map { p ->
            mapOf(
                "type" to "Feature", "geometry" to line(p.range),
                "properties" to mapOf(
                    "kind" to if (p.kind == SegmentKind.RUN || p.kind == SegmentKind.LIFT) p.kind.raw else "other",
                    "dim" to p.dim,
                ),
            )
        } + parts.heat.map { p ->
            mapOf("type" to "Feature", "geometry" to line(p.range), "properties" to mapOf("kind" to "heat", "kmh" to p.speed * 3.6, "dim" to false))
        }
        return json(mapOf("type" to "FeatureCollection", "features" to features)).toString()
    }

    /** GeoJSON für [MapStyle.TRACK_POINTS_SOURCE]: schnellster Punkt, Sprünge und eine Markierung. */
    fun pointsGeoJson(parts: Parts = parts(), marker: GeoPoint? = null, markerLabel: String? = null): String {
        val features = mutableListOf<Any?>()
        fun point(p: GeoPoint, role: String, label: String) = mapOf(
            "type" to "Feature", "properties" to mapOf("role" to role, "label" to label),
            "geometry" to mapOf("type" to "Point", "coordinates" to listOf(p.longitude, p.latitude)),
        )
        parts.fastest?.let { features += point(points[it].coordinate, "fastest", label(it)) }
        for (j in parts.jumps) features += point(j.coordinate, "jump", jumpLabel(j.airtime))
        if (marker != null) features += point(marker, "cursor", markerLabel ?: "")
        return json(mapOf("type" to "FeatureCollection", "features" to features)).toString()
    }

    companion object {
        /** So viele Abschnitte am Ende können sich während der Aufnahme noch ändern. */
        const val OPEN_PARTS = 2

        /** Kurvenlage in Grad, die auf den Höchstwert der Tempo-Skala fällt. */
        const val LEAN_SCALE_MAX = 60.0

        /** Fusionierte Bahn als Track (5 Punkte pro Sekunde), eingefärbt nach Tempo oder Kurvenlage (wie `MapTrack.fused`). */
        fun fused(
            run: FusedRun, lean: List<Double>?, coloring: Coloring, highlight: IntRange? = null,
            jumps: List<com.greg.skitracker.core.analysis.MotionTechnique.Jump> = emptyList(), topSpeed: Double? = null,
        ): MapTrack {
            val n = run.samples.size
            val dt = (run.samples.lastOrNull()?.t ?: 1.0) / maxOf(n, 1)
            val step = maxOf(1, (0.2 / maxOf(dt, 0.01)).roundToInt())
            val points = ArrayList<TrackPoint>()
            val index = ArrayList<Int>()
            var i = 0
            while (i < n) {
                val smp = run.samples[i]
                val c = run.coordinate(smp)
                val value = when (coloring) {
                    Coloring.SPEED -> smp.bodySpeed
                    Coloring.LEAN -> minOf(abs(lean?.getOrNull(i) ?: 0.0), LEAN_SCALE_MAX) / LEAN_SCALE_MAX * (SpeedScale.maxKmh / 3.6)
                }
                points += TrackPoint(run.date(smp), GeoPoint(c.latitude, c.longitude), c.altitude, value, maxOf(smp.sigmaEast, smp.sigmaNorth))
                index += i
                i += step
            }
            if (points.size < 2) return MapTrack(emptyList(), emptyList())
            val segment = Segment(SegmentKind.RUN, points.first().timestamp, points.last().timestamp, 0, points.size - 1)
            val mapped = highlight?.let { h ->
                val lo = index.indexOfFirst { it >= h.first }.takeIf { it >= 0 } ?: 0
                val hi = index.indexOfLast { it <= h.last }.takeIf { it >= 0 } ?: (points.size - 1)
                lo..maxOf(lo, hi)
            }
            return MapTrack(
                points, listOf(segment),
                revision = points.size + (if (coloring == Coloring.LEAN) 1_000_000 else 0) + (mapped?.first ?: -1) * 7,
                highlight = mapped ?: 0..(points.size - 1), heatmap = true, coloring = coloring, topSpeed = topSpeed,
                jumps = jumps.mapNotNull { j -> points.minByOrNull { abs(it.timestamp - j.time) }?.let { JumpMark(it.coordinate, j.airtime) } },
            )
        }

        fun speedLabel(v: Double) = String.format(Locale.GERMANY, "%.1f km/h", v * 3.6)
        fun jumpLabel(air: Double) = String.format(Locale.GERMANY, "Sprung %.1f s", air)

        /** GeoJSON für den eigenen Standort. */
        /** GeoJSON für [MapStyle.ROUTE_SOURCE]. */
        fun routeGeoJson(route: List<GeoPoint>): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to if (route.size < 2) emptyList() else listOf(
                    mapOf("type" to "Feature", "properties" to emptyMap<String, Any?>(),
                        "geometry" to mapOf("type" to "LineString", "coordinates" to route.map { listOf(it.longitude, it.latitude) })),
                ),
            ),
        ).toString()

        /** GeoJSON aus mehreren Linien ohne Eigenschaften, für [MapStyle.SUN_SOURCE] und [MapStyle.FADED_SOURCE]. */
        fun linesGeoJson(lines: List<List<GeoPoint>>): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to if (lines.isEmpty()) emptyList() else listOf(
                    mapOf("type" to "Feature", "properties" to emptyMap<String, Any?>(),
                        "geometry" to mapOf("type" to "MultiLineString", "coordinates" to lines.map { l -> l.map { listOf(it.longitude, it.latitude) } })),
                ),
            ),
        ).toString()

        /** GeoJSON für [MapStyle.HIGHLIGHT_SOURCE]: alle Stränge in der Pistenfarbe. */
        fun highlightGeoJson(highlight: MapHighlight?): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to if (highlight == null || highlight.lines.isEmpty()) emptyList() else listOf(
                    mapOf("type" to "Feature", "properties" to mapOf("color" to (highlight.difficulty?.let { MapStyle.pisteColor(it) } ?: "#14284F")),
                        "geometry" to mapOf("type" to "MultiLineString", "coordinates" to highlight.lines.map { l -> l.map { listOf(it.longitude, it.latitude) } })),
                ),
            ),
        ).toString()

        /** GeoJSON für [MapStyle.PLACES_SOURCE]; [selected] = `key` der angetippten Hütte. */
        fun placesGeoJson(pins: PlacePins, selected: String?): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to pins.pins.map { pin ->
                    mapOf(
                        "type" to "Feature",
                        "properties" to mapOf("icon" to PlacePins.imageName(pin.place.kind, pin.isBeside, pin.place.key == selected), "name" to (pin.place.name ?: "")),
                        "geometry" to mapOf("type" to "Point", "coordinates" to listOf(pin.place.lon, pin.place.lat)),
                    )
                },
            ),
        ).toString()

        /** GeoJSON für [MapStyle.FRIENDS_SOURCE]. */
        fun friendsGeoJson(friends: List<FriendPin>): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to friends.map { f ->
                    mapOf(
                        "type" to "Feature",
                        "properties" to mapOf("initial" to f.initial, "label" to "${f.name}\n${f.detail}", "color" to f.color),
                        "geometry" to mapOf("type" to "Point", "coordinates" to listOf(f.point.longitude, f.point.latitude)),
                    )
                },
            ),
        ).toString()

        /** [heading]: Blickrichtung in Grad ab Nord, null = unbekannt (dann kein Kegel). */
        fun meGeoJson(p: GeoPoint?, heading: Double? = null): String = json(
            mapOf(
                "type" to "FeatureCollection",
                "features" to listOfNotNull(p?.let {
                    mapOf("type" to "Feature", "properties" to (heading?.let { h -> mapOf("heading" to h) } ?: emptyMap<String, Any?>()),
                        "geometry" to mapOf("type" to "Point", "coordinates" to listOf(it.longitude, it.latitude)))
                }),
            ),
        ).toString()
    }
}

/** Die angetippte Piste (alle ihre Stränge), der Lift, die Hütte oder das WC, auf der Karte hervorgehoben. [difficulty] null = Lift. */
data class MapHighlight(
    val id: String, val lines: List<List<GeoPoint>>, val difficulty: PisteDifficulty?,
    /** Nur bei Hütte und WC: ihr Ort, dann ohne [lines]. */
    val point: GeoPoint? = null,
) {
    companion object {
        /** Anteil der Kartenhöhe, den das Blatt unten verdeckt, solange die Karte bedienbar bleibt. */
        const val SHEET_FRACTION = 0.42f

        fun of(place: com.greg.skitracker.core.domain.ResortPlace) = MapHighlight(place.key, emptyList(), null, place.point)

        fun of(groupKey: String, resort: Resort): MapHighlight? {
            if (groupKey.startsWith("lift:")) {
                val lines = resort.lifts.filter { it.groupKey == groupKey }.map { it.line }
                return if (lines.isEmpty()) null else MapHighlight(groupKey, lines, null)
            }
            val pistes = resort.pistes.filter { it.groupKey == groupKey }
            val piste = pistes.firstOrNull() ?: return null
            return MapHighlight(groupKey, pistes.filter { !it.isArea }.map { it.line }, piste.difficulty)
        }
    }
}

/** Zusätzliche Ebenen der Karte: geplante Route (Navigation), Freunde (Crew), Sonne und die angetippte Piste, wie `MapOverlays.swift`. */
data class MapOverlays(
    val route: List<GeoPoint> = emptyList(),
    val friends: List<FriendPin> = emptyList(),
    /** Pistenstücke in der Sonne; null = Ebene aus. */
    val sun: com.greg.skitracker.core.sun.SunSnapshot? = null,
    /** Diese Linien sind auf der Karte blass: heute geschlossen oder gerade nicht gefragt. */
    val faded: List<List<GeoPoint>> = emptyList(),
    /** Hütten und WCs. */
    val places: List<com.greg.skitracker.core.domain.ResortPlace> = emptyList(),
    /** Angetippte Piste, Lift, Hütte oder WC. */
    val highlight: MapHighlight? = null,
) {
    companion object {
        val NONE = MapOverlays()
    }
}

/** Ein Freund auf der Karte: Kreis in seiner Farbe ([color] „#RRGGBB“) mit Anfangsbuchstabe, darunter Name und was er macht. */
data class FriendPin(val id: String, val initial: String, val name: String, val point: GeoPoint, val color: String, val detail: String)
