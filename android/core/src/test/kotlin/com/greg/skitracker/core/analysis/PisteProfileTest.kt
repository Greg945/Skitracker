package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.GeoMath
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Höhenprofil der Pisten: aus den mitgelieferten Daten für jede Piste, von oben nach unten. */
class PisteProfileTest {
    private val start = GeoPoint(46.98, 10.32)

    private fun way(id: String, a: Double, b: Double, heights: Pair<Double, Double>, side: Double = 0.0): Piste {
        val base = GeoMath.destination(start, 0.0, side)
        return Piste(
            id = id, ref = "99", name = null, difficulty = PisteDifficulty.INTERMEDIATE, isArea = false, isConnection = false,
            line = listOf(a, b).map { GeoMath.destination(base, 90.0, it) }, length = abs(b - a),
            minElevation = minOf(heights.first, heights.second), maxElevation = maxOf(heights.first, heights.second), elevations = heights.toList(),
        )
    }

    @Test
    fun joinsWaysAndRunsDownhill() {
        // Zweites Stück bergauf eingezeichnet: Es wird umgedreht und angehängt.
        val all = PisteProfile.all(listOf(way("a", 0.0, 1000.0, 2500.0 to 2300.0), way("b", 1800.0, 1000.0, 1900.0 to 2300.0)), null)
        assertEquals(1, all.size)
        val p = all.first()
        assertEquals(1800.0, p.length, 40.0)
        assertEquals(2500.0, p.top, 2.0)
        assertEquals(1900.0, p.bottom, 12.0)
        assertEquals(50.0, p.steepest, 2.0)   // 400 m auf 800 m
        assertTrue(p.steepestAt > 1000)
        assertNull(p.flat)
        assertTrue(p.samples.zipWithNext().all { (a, b) -> a.altitude >= b.altitude })
    }

    @Test
    fun separateStrandsGetTheirOwnProfile() {
        val all = PisteProfile.all(listOf(way("a", 0.0, 1000.0, 2500.0 to 2300.0), way("b", 0.0, 600.0, 2200.0 to 2100.0, side = 500.0)), null)
        assertEquals(2, all.size)
        assertTrue(all.first().length > all.last().length)
    }

    @Test
    fun steepnessFollowsThePisteClasses() {
        assertEquals(PisteProfile.Steepness.EASY, PisteProfile.Steepness.of(25.0))
        assertEquals(PisteProfile.Steepness.MEDIUM, PisteProfile.Steepness.of(33.0))
        assertEquals(PisteProfile.Steepness.STEEP, PisteProfile.Steepness.of(41.0))
        assertEquals(PisteProfile.Steepness.EASY, PisteProfile.Steepness.of(-3.0))
    }

    /** Länge, Höhen und Gefälle im Kopf kommen von derselben Abfahrt wie das Höhenprofil, nicht aus der Summe aller Varianten. */
    @Test
    fun factsMatchTheProfile() {
        val resort = Fixtures.ischgl
        for ((ref, length) in listOf("13" to 1200.0, "11" to 1800.0, "12" to 2400.0)) {
            val key = "piste:$ref"
            val profile = PisteProfile.all(resort.pistes.filter { it.groupKey == key }, null).first()
            val facts = resort.factsForPisteGroup(key, profile)
            assertEquals(length, facts.length, 100.0, ref)
            assertEquals(profile.length, facts.length)
            assertEquals(profile.gradient, facts.gradient!!, 0.001)
            // Ohne Profil der längste einzelne Weg, nie die Summe
            assertTrue(resort.factsForPisteGroup(key).length <= profile.length + 100, ref)
        }
    }

    /** Jede Piste im Paket, die nicht nur ein Stummel ist, hat ein Profil mit passenden Höhen. */
    @Test
    fun everyPisteOfIschglHasAProfile() {
        val resort = Fixtures.ischgl
        for ((key, ways) in resort.pistes.groupBy { it.groupKey }) {
            // Verbindungen aus einzelnen Stummeln haben keins.
            if (ways.none { !it.isArea && it.length >= 80 }) continue
            val top = ways.mapNotNull { it.maxElevation }.maxOrNull() ?: 0.0
            val bottom = ways.mapNotNull { it.minElevation }.minOrNull() ?: 0.0
            val all = PisteProfile.all(ways, null)
            assertTrue(all.isNotEmpty(), key)
            for (p in all) assertTrue(p.top <= top + 5 && p.bottom >= bottom - 5, key)
        }
    }

    @Test
    fun rankingSortsAndFilters() {
        val ranking = PisteRanking(Fixtures.ischgl, null)
        assertTrue(ranking.entries.size > 60)
        assertTrue(ranking.sorted(PisteRanking.Order.STEEPEST).zipWithNext().all { (a, b) -> a.steepest >= b.steepest })
        val blue = ranking.sorted(PisteRanking.Order.LONGEST, PisteCollection.Level.BLUE)
        assertTrue(blue.isNotEmpty() && blue.size < ranking.entries.size)
        assertTrue(blue.all { PisteCollection.Level.of(it.difficulty) == PisteCollection.Level.BLUE })
        assertTrue(ranking.sorted(PisteRanking.Order.NO_FLAT).all { it.profile.flat == null })
    }

    @Test
    fun profileAlongARouteStep() {
        // 30 % Gefälle nach Osten
        val slope = ElevationModel { latitude, longitude -> 2500 - 0.3 * GeoMath.distance(GeoPoint(latitude, 10.32), GeoPoint(latitude, longitude)) }
        val line = listOf(0.0, 300.0, 500.0).map { GeoMath.destination(start, 90.0, it) }
        assertEquals(30.0, PisteProfile.along(line, slope)!!.steepest, 1.0)
        assertNull(PisteProfile.along(line.take(1), slope))
    }
}
