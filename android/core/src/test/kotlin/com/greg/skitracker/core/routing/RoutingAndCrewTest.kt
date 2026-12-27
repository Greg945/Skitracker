package com.greg.skitracker.core.routing

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.levels
import com.greg.skitracker.core.analysis.nearestUndriven
import com.greg.skitracker.core.analysis.nextMilestone
import com.greg.skitracker.core.crew.CrewRider
import com.greg.skitracker.core.crew.CrewStats
import com.greg.skitracker.core.crew.CrewRanking
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.crew.HeadToHead
import com.greg.skitracker.core.geo.GeoMath
import kotlin.math.ceil
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.test.assertNull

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

    /** Ein Tipp auf die Karte springt auf die nächste Piste, weit weg vom Skigebiet auf nichts. */
    @Test
    fun tapSnapsToTheNearestPiste() {
        val piste = resort.pistes.first { !it.isArea && !it.ref.isNullOrEmpty() && it.line.size > 6 }
        val on = piste.line[piste.line.size / 2]
        val entry = assertNotNull(net.entry(on))
        assertTrue(GeoMath.distance(entry.point, on) < 25 && entry.key != null)
        val beside = on.copy(latitude = on.latitude + 0.0002)   // rund 22 m daneben
        assertTrue(GeoMath.distance(assertNotNull(net.entry(beside)).point, beside) <= 25)
        assertNull(net.entry(com.greg.skitracker.core.domain.GeoPoint(48.1, 11.6)))
    }

    @Test
    fun pistesHaveElevationsFromThePackage() {
        assertTrue(resort.pistes.count { it.elevations != null } > resort.pistes.size / 2)
    }

    /** Ein Lift hat in der Route nur Anfang und Ende. Mitten auf der Fahrt ist man trotzdem auf der Route (iOS 4.23). */
    @Test
    fun ridingALiftIsOnTheRoute() {
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val hops = assertNotNull(net.route(start, net.goalNodes("lift:B4"), SkiNetwork.Ability.INTERMEDIATE))
        val route = SkiRoute(hops, resort, "B4")
        val lifts = route.steps.filter { it.kind is SkiRoute.Step.Kind.Lift }
        assertTrue(lifts.isNotEmpty())
        for (step in lifts) {
            val a = step.line[0]; val b = step.line[1]
            val middle = com.greg.skitracker.core.domain.GeoPoint((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2)
            val p = route.progress(middle, step.offset)
            assertTrue(p.offRoute < SkiRoute.OFF_ROUTE_LIMIT, "${step.title}: ${p.offRoute}")
            kotlin.test.assertEquals(step.index, p.stepIndex)
        }
    }

    /** Runde über neue Pisten: jede einmal, in der Zeit, passend zum Können und ohne geschlossene (iOS 4.24). */
    @Test
    fun tourOverNewPistes() {
        val start = resort.lifts.first { it.groupKey == "lift:A1" }.line.last()
        val wanted = com.greg.skitracker.core.analysis.PisteCollection(resort, com.greg.skitracker.core.analysis.RecordBook(emptyList())).items.map { it.key }.toSet()
        val tour = assertNotNull(PisteTour.plan(net, start, wanted, SkiNetwork.Ability.EASY, maxTime = 3600.0))
        assertTrue(tour.keys.size >= 3, "${tour.keys}")
        kotlin.test.assertEquals(tour.keys.size, tour.keys.toSet().size)
        assertTrue(tour.time <= 3600)
        assertTrue(tour.hops.zipWithNext().all { (a, b) -> com.greg.skitracker.core.geo.GeoMath.distance(a.to, b.from) < 1 })
        for (hop in tour.hops) (hop.kind as? SkiNetwork.EdgeKind.Piste)?.let { assertTrue(SkiNetwork.Ability.EASY.allows(it.difficulty)) }

        val first = tour.keys.first()
        val other = assertNotNull(PisteTour.plan(net, start, wanted, SkiNetwork.Ability.EASY, avoiding = setOf(first), maxTime = 3600.0))
        assertTrue(first !in other.keys)
        assertTrue(other.hops.none { it.pisteKey == first })

        // Unterwegs: Gefahrenes fällt weg, der Rest behält die Reihenfolge
        val route = SkiRoute(tour.hops, resort, "")
        kotlin.test.assertEquals(tour.keys, route.remaining(tour.keys, 0.0))
        val left = route.remaining(tour.keys, route.distance * 0.6)
        assertTrue(left.isNotEmpty() && left.size < tour.keys.size, "$left")
        kotlin.test.assertEquals(left, PisteTour.along(left, net, start, SkiNetwork.Ability.EASY)?.keys?.toList())
        assertTrue(route.remaining(tour.keys, route.distance).isEmpty())
    }

    /** Kurz vor Betriebsschluss plant die Runde nichts mehr, von dem man nicht heimkommt (iOS 4.26). */
    @Test
    fun tourLeavesTimeForTheWayHome() {
        val start = resort.lifts.first { it.groupKey == "lift:A1" }.line.last()
        val wanted = com.greg.skitracker.core.analysis.PisteCollection(resort, com.greg.skitracker.core.analysis.RecordBook(emptyList())).items.map { it.key }.toSet()
        val closing = resort.lifts.associate { it.groupKey to 16 * 60 }
        val home = WayHome(net, resort, WayHome.Base.ISCHGL, closing, ability = SkiNetwork.Ability.INTERMEDIATE)
        fun tour(hour: Double) = PisteTour.plan(net, start, wanted, SkiNetwork.Ability.INTERMEDIATE, maxTime = 3 * 3600.0,
            limits = PisteTour.Limits(hour * 3600, closing, home))
        val morning = assertNotNull(tour(9.0))
        val late = tour(15.5)
        assertTrue(morning.keys.size > (late?.keys?.size ?: 0))
        kotlin.test.assertNull(tour(19.0))
        if (late != null) {
            val latest = assertNotNull(home.latestDeparture(late.hops.last().to))
            assertTrue(15.5 * 3600 + late.time * 1.3 <= latest.latest + 60)
        }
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

    private fun stats(winter: Int = 2026, runs: Int = 30, descent: Double, top: Double, pistes: Int) =
        CrewStats(winter, days = 5, runs = runs, descent = descent, topSpeed = top, pistes = pistes, pisteTotal = 10)

    @Test
    fun headToHeadAndRanking() {
        val mine = stats(descent = 12_000.0, top = 20.0, pistes = 2)
        val theirs = stats(descent = 9_000.0, top = 22.0, pistes = 3)
        val h2h = HeadToHead(mine, theirs)
        assertEquals(1, h2h.myScore)
        assertEquals(2, h2h.theirScore)
        val me = CrewRider(CrewRider.ME, "Greg", "#3A5BF0", mine)
        val alex = CrewRider("a", "Alex", "#7A5CFF", theirs)
        val old = CrewRider("b", "Ben", "#7A5CFF", stats(winter = 2025, descent = 90_000.0, top = 30.0, pistes = 1))
        val silent = CrewRider("c", "Cem", "#7A5CFF", null)
        assertEquals(listOf("Alex"), CrewRanking.ahead(me, listOf(alex, old, silent)).map { it.name })
        // Ohne Werte oder mit Werten vom letzten Winter steht niemand in der Rangliste
        assertEquals(listOf("Greg", "Alex"), CrewRanking.ranked(listOf(silent, old, alex, me), HeadToHead.Metric.DESCENT).map { it.name })
    }

    @Test
    fun statsAreCompactTolerantAndBounded() {
        val s = stats(descent = 41_300.0, top = 22.4, pistes = 7).copy(maxLean = 52.0, longestAirtime = 0.9, today = CrewStats.Day.of(1_797_940_800.0, 9, 4_120.4, 20.123))
        val text = json.encodeToString(CrewStats.serializer(), s)
        assertTrue(text.length < 260, text)
        assertEquals(s, json.decodeFromString(CrewStats.serializer(), text))
        assertEquals(4_120.0, s.today?.descent)
        assertEquals(20.12, s.today?.topSpeed)
        // Wie iOS es schreibt (ganze Zahlen ohne „.0“)
        val ios = json.decodeFromString(CrewStats.serializer(), """{"winter":2026,"days":7,"runs":88,"descent":41300,"distance":212000,"top":22.4,"pistes":31,"of":77,"air":0.9,"lean":52,"today":{"day":"2026-12-23","runs":9,"descent":4120,"top":20.1}}""")
        assertEquals(31, ios.pistes); assertEquals(77, ios.pisteTotal); assertEquals("2026-12-23", ios.today?.day); assertEquals(52.0, ios.maxLean)
        val odd = json.decodeFromString(CrewStats.serializer(), """{"winter":2026,"runs":1e300,"descent":-5,"top":9999,"pistes":"viele","today":7}""")
        assertEquals(1_000_000, odd.runs); assertEquals(0.0, odd.descent); assertEquals(100.0, odd.topSpeed)
        assertEquals(0, odd.pistes); assertNull(odd.today); assertEquals(0.0, odd.completion)
    }

    @Test
    fun liveDayIsAddedOnce() {
        val zone = java.time.ZoneId.of("Europe/Vienna")
        val now = java.time.ZonedDateTime.of(2026, 12, 23, 12, 0, 0, 0, zone).toEpochSecond().toDouble()
        val base = stats(runs = 30, descent = 10_000.0, top = 20.0, pistes = 2)
        val first = base.addingLive(now, 4, 1_500.0, 9_000.0, 18.0, zone)
        assertEquals(6, first.days); assertEquals(34, first.runs); assertEquals(11_500.0, first.descent); assertEquals(20.0, first.topSpeed)
        assertEquals(4, first.today(now, zone)?.runs); assertEquals(18.0, first.today(now, zone)?.topSpeed)
        // Zweite Aufzeichnung am selben Tag: kein neuer Skitag, heute zählt beides
        val second = first.addingLive(now, 2, 500.0, 1_000.0, 25.0, zone)
        assertEquals(6, second.days); assertEquals(6, second.today(now, zone)?.runs); assertEquals(2_000.0, second.today(now, zone)?.descent); assertEquals(25.0, second.topSpeed)
        assertNull(second.today(now + 86_400, zone))
        // Neuer Winter beginnt bei null, die Pisten-Sammlung bleibt
        val next = second.addingLive(now + 340 * 86_400, 1, 300.0, 900.0, 10.0, zone)
        assertEquals(2027, next.winter); assertEquals(1, next.days); assertEquals(1, next.runs); assertEquals(2, next.pistes)
    }

    private val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }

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
