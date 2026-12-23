package com.greg.skitracker.core.routing

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.levels
import com.greg.skitracker.core.analysis.nearestUndriven
import com.greg.skitracker.core.analysis.nextMilestone
import com.greg.skitracker.core.crew.CrewCard
import com.greg.skitracker.core.crew.CrewRanking
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.crew.HeadToHead
import com.greg.skitracker.core.geo.GeoMath
import kotlin.math.ceil
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Navigation auf der Piste, Pisten-Fortschritt und Crew (wie `RoutingAndCrewTests.swift`). */
class RoutingAndCrewTest {
    private val resort get() = Fixtures.ischgl
    private val net by lazy { SkiNetwork(resort) }

    /** Von jeder wählbaren Station und jeder Piste oben kommt man ins Netz (Startort, wie iOS 4.2). */
    @Test
    fun everySelectableStartIsOnTheNetwork() {
        for (key in resort.lifts.map { it.groupKey }.toSet()) {
            for (end in StationEnd.entries) {
                val p = assertNotNull(resort.station(end, key), "$key ohne Station")
                assertTrue(net.near(p, net.tuning.startRadius).isNotEmpty(), "$key $end")
            }
        }
        for (key in resort.pistes.filter { !it.isArea && !it.ref.isNullOrEmpty() }.map { it.groupKey }.toSet()) {
            val p = assertNotNull(resort.topOfPiste(key), "$key ohne Anfang")
            assertTrue(net.near(p, net.tuning.startRadius).isNotEmpty(), key)
        }
    }

    /** Mehrere Sektionen: Tal ganz unten in Ischgl, Berg ganz oben auf der Idalp. */
    @Test
    fun stationsSpanAllSections() {
        val sections = resort.lifts.filter { it.groupKey == "lift:A1" }
        assertTrue(sections.size > 1)
        val bottom = assertNotNull(resort.station(StationEnd.BOTTOM, "lift:A1"))
        val top = assertNotNull(resort.station(StationEnd.TOP, "lift:A1"))
        assertTrue(sections.all { GeoMath.distance(bottom, top) >= GeoMath.length(it.line) * 0.9 })
    }

    @Test
    fun pistesHaveElevationsFromThePackage() {
        assertTrue(resort.pistes.count { it.elevations != null } > resort.pistes.size / 2)
    }

    @Test
    fun networkConnectsVillageToGreitspitzWithBluePistesOnly() {
        assertTrue(net.nodes.size > 1000)
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val hops = assertNotNull(net.route(start, net.goalNodes("lift:B4"), SkiNetwork.Ability.EASY))
        val route = SkiRoute(hops, resort, "B4")
        assertTrue(route.liftCount >= 1)
        for (step in route.steps) {
            val k = step.kind
            if (k is SkiRoute.Step.Kind.Piste) assertTrue(SkiNetwork.Ability.EASY.allows(k.difficulty), step.title)
        }
        assertTrue(route.distance > 1000)
        assertTrue(route.time > 300)
    }

    @Test
    fun pistesAreOnlySkiedDownhill() {
        val top = resort.lifts.first { it.groupKey == "lift:A2" }.line.last()
        val hops = assertNotNull(net.route(top, net.goalNodes("lift:A2"), SkiNetwork.Ability.EXPERT))
        assertEquals(0, SkiRoute(hops, resort, "A2").liftCount)
    }

    @Test
    fun progressAlongRouteAndOffRoute() {
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val hops = assertNotNull(net.route(start, net.goalNodes("lift:B4"), SkiNetwork.Ability.INTERMEDIATE))
        val route = SkiRoute(hops, resort, "B4")
        val mid = route.line[route.line.size / 2]
        val p = route.progress(mid)
        assertTrue(p.offRoute < 1)
        assertTrue(p.along > 0 && p.remaining > 0)
        val far = GeoMath.destination(mid, 90.0, 300.0)
        assertTrue(route.progress(far).offRoute > SkiRoute.OFF_ROUTE_LIMIT)
        assertTrue(route.progress(route.line.last()).arrived)
    }

    @Test
    fun milestoneAndLevelsForEmptySeason() {
        val c = PisteCollection(resort, RecordBook(emptyList()))
        assertEquals(c.items.count { it.level != null }, c.levels.sumOf { it.total })
        val next = assertNotNull(c.nextMilestone)
        assertEquals(0.1, next.target)
        assertEquals(ceil(0.1 * c.items.size).toInt(), next.missing)
        val here = resort.lifts.first { it.groupKey == "lift:A1" }.line.last()
        val nearest = assertNotNull(c.nearestUndriven(here, resort))
        assertTrue(nearest.second < 1500)
    }

    @Test
    fun crewCardRoundTripAndHeadToHead() {
        val me = CrewCard.create("Greg", "#FF7A1A", 1_800_000_000.0, "ischgl")
            .copy(descent = 12_000.0, topSpeed = 20.0, runs = 30, pistes = listOf("piste:1", "piste:2"), pisteTotal = 10)
        val friend = CrewCard.create("Alex", "#7A5CFF", 1_800_000_000.0, "ischgl")
            .copy(descent = 9_000.0, topSpeed = 22.0, runs = 30, pistes = listOf("piste:1", "piste:2", "piste:3"), pisteTotal = 10)
        val text = String(friend.encoded())
        assertTrue(text.contains("\"updated\" : \"2027-01-15T08:00:00Z\"") || text.contains("\"updated\": \"2027-01-15T08:00:00Z\""), text)
        assertEquals(friend, CrewCard.decode(friend.encoded()))
        val h2h = HeadToHead(me, friend)
        assertEquals(1, h2h.myScore)
        assertEquals(2, h2h.theirScore)
        assertEquals(listOf("Alex"), CrewRanking.ahead(me, listOf(friend)).map { it.name })
        assertEquals("Greg", CrewRanking.ranked(listOf(me, friend), HeadToHead.Metric.DESCENT).first().name)
    }

    @Test
    fun crewCardDecodesToleratesMissingFields() {
        val card = CrewCard.decode("""{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Sam"}""".toByteArray())
        assertEquals("Sam", card.name)
        assertTrue(card.pistes.isEmpty() && card.completion == 0.0)
    }

    @Test
    fun demoFriendLoopsOverRealPistesAndLifts() {
        val alex = DemoFriend(net, resort)
        assertTrue(!alex.isEmpty)
        assertTrue(alex.cycle > 20 * 60)
        assertTrue(alex.pisteKeys.size >= 3)
        var sawLift = false
        var sawPiste = false
        for (k in 0 until 40) {
            val p = assertNotNull(alex.position(978_307_200.0 + k * 120.0))
            assertTrue(resort.manifest.contains(p.point))
            if (p.onLift) sawLift = true else sawPiste = true
        }
        assertTrue(sawLift && sawPiste)
        assertEquals(alex.position(978_308_200.0), alex.position(978_308_200.0))
        assertEquals(0L, DemoFriend.stableHash("") - 5381L)
    }
}
