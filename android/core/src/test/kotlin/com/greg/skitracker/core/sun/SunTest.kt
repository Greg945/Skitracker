package com.greg.skitracker.core.sun

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortManifest
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.TerrainTiles
import com.greg.skitracker.core.resort.ResortParser
import com.greg.skitracker.core.weather.ResortWeather
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import java.io.File
import java.time.OffsetDateTime
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Sonnenstand, Bergschatten und Sonnenzeiten der Pisten (wie `SunTests.swift`). */
class SunTest {
    private fun date(s: String) = OffsetDateTime.parse(s).toEpochSecond().toDouble()
    private val ischgl = GeoPoint(46.98, 10.29)
    private val zone = SunService.ZONE

    /** Ebene auf 2000 m, optional mit einer hohen Wand südlich einer Breite. */
    private fun plain(wallSouthOf: Double? = null) = ElevationModel { lat, _ -> if (wallSouthOf != null && lat < wallSouthOf) 4000.0 else 2000.0 }

    private fun resort(pistes: List<Piste>) =
        Resort(ResortManifest("test", "Test", listOf(10.29, 46.98), 12.0, listOf(10.2, 46.9, 10.4, 47.1), attribution = ""), pistes, emptyList())

    private fun piste(id: String, ref: String, latitude: Double) = Piste(
        id, ref, null, PisteDifficulty.EASY, isArea = false, isConnection = false,
        line = listOf(GeoPoint(latitude, 10.29), GeoPoint(latitude, 10.30)), length = 760.0, minElevation = null, maxElevation = null,
    )

    @Test
    fun solarPositionMatchesAlmanac() {
        // Wahrer Mittag: 90° − Breite ± Ekliptikschiefe, genau im Süden
        val winter = SolarPosition.of(date("2026-12-22T12:17:10+01:00"), ischgl)
        assertTrue(abs(winter.elevation - 19.6) < 0.15, "${winter.elevation}")
        assertTrue(abs(winter.azimuth - 180) < 0.5, "${winter.azimuth}")
        val summer = SolarPosition.of(date("2026-06-21T13:20:45+02:00"), ischgl)
        assertTrue(abs(summer.elevation - 66.46) < 0.1, "${summer.elevation}")
        // Tagundnachtgleiche: Aufgang fast genau im Osten
        val morning = SolarPosition.of(date("2027-03-20T06:26:00+01:00"), ischgl)
        assertTrue(abs(morning.elevation) < 1 && abs(morning.azimuth - 90) < 2)
        assertTrue(SolarPosition.of(date("2026-12-22T00:00:00+01:00"), ischgl).elevation < -50)
    }

    @Test
    fun plainIsSunnyFromSunriseToSunset() {
        val sun = SunExposure(resort(listOf(piste("a", "1", 46.98))), plain())
        val day = assertNotNull(sun.day("piste:1", date("2026-12-22T11:00:00+01:00"), zone))
        assertEquals(1, day.windows.size)
        assertTrue(abs(day.total - 8.4 * 3600) < 1200, "${day.total}")
        assertEquals(1.0, day.maxShare)
        assertNull(sun.day("piste:99", date("2026-12-22T11:00:00+01:00"), zone))
        assertTrue(sun.snapshot(date("2026-12-22T20:00:00+01:00")).lit.isEmpty())
    }

    @Test
    fun mountainInTheSouthCastsShadow() {
        // Wand 2000 m hoch: 1 km entfernt immer Schatten, 11 km entfernt (Horizont ~10°) mittags Sonne
        val r = resort(listOf(piste("a", "1", 46.95), piste("b", "2", 47.04)))
        val sun = SunExposure(r, plain(wallSouthOf = 46.941))
        val noon = date("2026-12-22T12:17:00+01:00")
        assertEquals(setOf("piste:2"), sun.snapshot(noon).sunnyGroups)
        val shaded = assertNotNull(sun.day("piste:1", noon, zone))
        assertFalse(shaded.isSunny(noon))
        val sunny = assertNotNull(sun.day("piste:2", noon, zone))
        assertTrue(sunny.isSunny(noon) && sunny.share(noon) == 1.0)
    }

    @Test
    fun splitKeepsLengthAndEnds() {
        val line = listOf(GeoPoint(46.98, 10.29), GeoPoint(46.9805, 10.2901), GeoPoint(46.983, 10.292))
        val pieces = SunExposure.split(line, 60.0)
        assertEquals(line.first(), pieces.first().first())
        assertEquals(line.last(), pieces.last().last())
        assertTrue(abs(pieces.sumOf { GeoMath.length(it) } - GeoMath.length(line)) < 0.1)
        assertTrue(pieces.all { GeoMath.length(it) < 61 })
        for (k in 1 until pieces.size) assertEquals(pieces[k - 1].last(), pieces[k].first())
    }

    /** Das grobe Gelände reicht weit über das Paket hinaus (Silvretta). Echtes Gelände braucht WebP, das gibt es nur am Gerät. */
    @Test
    fun coarseTerrainReachesBeyondTheResort() {
        val file = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.terrain.pmtiles")
        val tiles = assertNotNull(TerrainTiles.load(file) { TerrainTiles.Image(4, 4, IntArray(16) { 128 shl 16 }) })
        assertNotNull(tiles.coarseElevation(46.85, 10.15))
    }

    @Test
    fun planLabelsBelongToRealPistes() {
        val dir = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl")
        val plan = assertNotNull(ResortParser.planGeoreference(File(dir, "ischgl.pistenplan.json").readText()))
        val labels = assertNotNull(plan.labels)
        val resort = Fixtures.ischgl
        assertTrue(labels.all { resort.pisteForGroup(it.groupKey) != null })
        // Jede nummerierte Piste ist auf dem Plan antippbar
        assertEquals(resort.pistes.filter { !it.isArea }.mapNotNull { it.ref }.toSet(), labels.map { it.ref }.toSet())
        assertEquals("11", plan.label(2375.0, 1862.0, 40.0)?.ref)
        assertNull(plan.label(100.0, 100.0, 40.0))
    }

    @Test
    fun daylightRunsFromSunriseToSunset() {
        val day = assertNotNull(SolarPosition.daylight(date("2026-12-22T23:30:00+01:00"), ischgl, zone))
        assertTrue(abs(day.start - date("2026-12-22T08:03:00+01:00")) < 480)
        assertTrue(abs(day.end - date("2026-12-22T16:29:00+01:00")) < 480)
        // Polarnacht
        assertNull(SolarPosition.daylight(day.start, GeoPoint(80.0, 10.0), zone))
    }

    /** Der Zeitregler rechnet für die gewählte Zeit, die letzte Auswahl gewinnt, Schließen führt zurück zu jetzt. */
    @Test
    fun previewShowsTheChosenTime() = runBlocking {
        val now = date("2026-12-22T11:00:00+01:00")
        val service = SunService(resort(listOf(piste("a", "1", 46.98))), this, fixedNow = now) { plain() }
        val day = assertNotNull(service.daylight)
        service.openPreview()
        assertTrue(service.preview.value!!.let { day.start - 300 <= it && it <= day.end + 300 })
        for (minutes in listOf(60.0, 90.0, 120.0, 182.0)) service.select(day.start + minutes * 60)
        val chosen = day.start + 180 * 60 // auf 5 min gerundet
        assertEquals(chosen, service.preview.value)
        repeat(200) { if (service.snapshot.value?.date != chosen) delay(20) }
        assertEquals(chosen, service.snapshot.value?.date)
        assertEquals(setOf("piste:1"), service.snapshot.value?.sunnyGroups)
        service.closePreview()
        assertNull(service.preview.value)
        repeat(200) { if (service.snapshot.value?.date == chosen) delay(20) }
        assertEquals(now, service.snapshot.value?.date)
        service.openPreview()
        service.setOn(false)
        assertNull(service.preview.value)
        Unit
    }

    @Test
    fun statusNamesTheChosenTime() {
        val noon = date("2026-12-22T12:00:00+01:00")
        val day = SunDay(listOf(TimeSpan(noon, noon + 7200)), listOf(1.0), noon, 7200.0)
        assertEquals("Jetzt sonnig, noch bis 14:00 Uhr", SunText.status(day, noon))
        assertEquals("Um 11:00 Uhr schattig, Sonne ab 12:00 Uhr", SunText.status(day, noon, noon - 3600))
        assertEquals("Um 14:30 Uhr keine Sonne mehr", SunText.status(day, noon, noon + 9000))
    }

    /** Berg: jetzt Schneefall, laut Vorhersage um 13 Uhr Nebel, ab 14 Uhr klar. */
    private fun weather(fetched: Double): ResortWeather {
        fun place(code: Int, hours: List<ResortWeather.Hour> = emptyList()) =
            ResortWeather.Place("Berg", 2800.0, ResortWeather.Current(fetched, -5.0, code, 10.0, 20.0), emptyList(), hours)
        val hours = listOf(12 to 73, 13 to 45, 14 to 0, 15 to 2).map { (hour, code) ->
            ResortWeather.Hour(date("2026-12-22T$hour:00:00+01:00"), -5.0, code, 20.0, 0.0)
        }
        return ResortWeather(fetched, place(0), place(73, hours))
    }

    @Test
    fun cloudsAndFogHideTheSun() {
        val now = date("2026-12-22T12:00:00+01:00")
        val w = weather(now)
        fun cover(time: String) = SunService.cover(w, date("2026-12-22T$time:00+01:00"), now)
        assertEquals(SunCover.CLOUDS, cover("12:00"))
        assertEquals(SunCover.FOG, cover("13:10"))
        assertNull(cover("13:40"))
        assertNull(cover("15:00")) // teilweise bewölkt zählt als sonnig
        assertNull(cover("16:00")) // außerhalb der Vorhersage
        assertEquals("Gerade verdecken Wolken die Sonne", SunText.covered(SunCover.CLOUDS))
        assertEquals("Um 13:10 Uhr verdeckt Nebel die Sonne", SunText.covered(SunCover.FOG, date("2026-12-22T13:10:00+01:00")))
    }

    @Test
    fun oldWeatherSaysNothingAboutClouds() {
        val now = date("2026-12-22T13:00:00+01:00")
        // Nach 2 h zählt statt des alten Messwerts die Vorhersage, nach 12 h gar nichts mehr
        assertEquals(SunCover.FOG, SunService.cover(weather(now - 3 * 3600), now, now))
        assertNull(SunService.cover(weather(now - 13 * 3600), now, now))
        assertNull(SunService.cover(null, now, now))
    }
}
