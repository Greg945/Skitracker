package com.greg.skitracker.core.map

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.tracking.SegmentDetector
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class MapStyleTest {
    @Test
    fun styleHasAllSourcesAndLayers() {
        val shade = MapStyle.Hillshade("file:///x/ischgl.hillshade.webp", listOf(listOf(10.2, 47.0), listOf(10.5, 47.0), listOf(10.5, 46.9), listOf(10.2, 46.9)))
        val text = MapStyle.build(
            Fixtures.ischgl, "file:///x/ischgl.basemap.pmtiles", "file:///x/world.basemap.pmtiles",
            "file:///x/alps.basemap.pmtiles", shade, "file:///x/glyphs", online = true,
        )
        val style = Json.parseToJsonElement(text).jsonObject
        val sources = style["sources"]!!.jsonObject
        for (s in listOf("world", "alps", "basemap", "online", "hillshade", "lifts", "track", "track-points", "me")) {
            assertTrue(s in sources, s)
        }
        val layers = style["layers"]!!.jsonArray.map { it.jsonObject }
        val ids = layers.map { it["id"]!!.jsonPrimitive.content }
        assertEquals(ids.size, ids.toSet().size, "Ebenen-IDs eindeutig")
        assertTrue("alps-earth" in ids && "basemap-earth" !in ids, "kein weißes Rechteck um das Skigebiet")
        assertTrue("Polygon" in layers.first { it["id"]!!.jsonPrimitive.content == "basemap-water" }["filter"].toString(), "Flüsse nicht als Fläche")
        // Jede Ebene verweist auf eine vorhandene Quelle.
        for (l in layers) l["source"]?.let { assertTrue(it.jsonPrimitive.content in sources, it.toString()) }
        // Die graue Bergkarte ist ein einziges Bild: keine Kacheln, die einzeln laden oder über das Skigebiet hinausreichen.
        assertEquals("image", sources["hillshade"]!!.jsonObject["type"]!!.jsonPrimitive.content)
        assertEquals(4, sources["hillshade"]!!.jsonObject["coordinates"]!!.jsonArray.size)
        assertTrue(sources.values.none { it.jsonObject["type"]!!.jsonPrimitive.content == "raster-dem" })
        assertTrue(ids.any { it.startsWith("runs-line-") })
        assertTrue(ids.indexOf("lifts-line") > ids.indexOfFirst { it.startsWith("runs-line-") })
        assertTrue(ids.last() == "me-dot")
        assertEquals("file:///x/glyphs/{fontstack}/{range}.pbf", style["glyphs"]!!.jsonPrimitive.content)
    }

    @Test
    fun trackGeoJsonWithHeatmap() {
        val (_, points) = Fixtures.track("ischgl_technique_demo.skireplay")
        val segments = SegmentDetector.detect(points)
        val run = segments.first { it.kind.raw == "run" }
        val track = MapTrack(points, segments, highlight = run.startIndex..run.endIndex, heatmap = true)
        val parts = track.parts()
        assertTrue(parts.heat.isNotEmpty())
        assertTrue(parts.fastest != null)
        val lines = Json.parseToJsonElement(track.lineGeoJson(parts)).jsonObject["features"]!!.jsonArray
        assertEquals(parts.segments.size + parts.heat.size, lines.size)
        val pts = Json.parseToJsonElement(track.pointsGeoJson(parts)).jsonObject["features"]!!.jsonArray
        assertEquals(1 + parts.jumps.size, pts.size)
    }

    /** Antippen eines Teilstücks hebt die ganze Piste hervor, nicht nur dieses Stück. */
    @Test
    fun highlightsEveryStrandOfThePiste() {
        val resort = Fixtures.ischgl
        val ways = resort.pistes.filter { it.groupKey == "piste:13" && !it.isArea }
        assertTrue(ways.size > 1)
        assertEquals(ways.size, MapHighlight.of("piste:13", resort)?.lines?.size)
        val lift = MapHighlight.of("lift:A1", resort)!!
        assertEquals(null, lift.difficulty)
        assertTrue(lift.lines.isNotEmpty())
    }
}
