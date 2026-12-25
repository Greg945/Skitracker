package com.greg.skitracker.core.status

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.routing.SkiNetwork
import com.greg.skitracker.core.routing.SkiRoute
import com.greg.skitracker.core.routing.WayHome
import kotlinx.coroutines.runBlocking
import java.io.File
import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Wie `StatusTests.swift`: offene Anlagen, Lawinenstufe, Heimweg. */
class StatusTest {
    private val zone = ZoneId.of("Europe/Vienna")
    private val now = 1_798_000_000.0

    private fun lift(ref: String, open: Boolean, hours: String = "09:00 -\n                16:00", slopes: List<Pair<String, Boolean>> = emptyList()) =
        """
        <div class="accordion-item facilities-accordion-item">
          <span class="icon icon-check facilities-accordion-item__status-icon facilities-accordion-item__status-icon--${if (open) "open" else "closed"}" role="img"></span>
          <span class="icon icon-infr-zub facilities-accordion-item__icon me-2" role="img"></span>
          <span>$ref</span> <h5 class="mb-0">Bahn $ref</h5>
        """ + slopes.joinToString("") { (r, o) ->
            """
            <div class="facilities-accordion-grid facilities-accordion-grid--slopes facilities-accordion-item__slopes">
              <span class="icon facilities-accordion-item__status-icon me-md-3 facilities-accordion-item__status-icon--${if (o) "open" else "closed"}"></span>
              <span class="status status--medium" title="Medium"> <span class="status__letter">M</span>
                </span>
                    $r
              </div>
            """
        } + "<td>Operating hours</td><td>$hours</td><td>Operating hours evening</td><td>19:00 - 20:30</td></div>"

    private fun page(blocks: List<String>) = "<html><div id=\"accordion-facilities\" class=\"accordion\">" + blocks.joinToString("") +
        "</div><div class=\"capacity-update\">\n Last update 23.12.2026, 01:20 o&#039;clock</div></html>"

    private fun normalDay() = listOf(
        lift("A1", true, "08:30 -\n 16:00", listOf("1" to true, "1a" to true)),
        lift("E5", false, slopes = listOf("41" to false, "40a" to true)),
        lift("E4", true, slopes = listOf("40a" to false, "41" to false)),
    ) + (1..20).map { lift("B$it", true, slopes = listOf("${it + 50}" to true)) }

    @Test fun readsLiftsPistesAndHours() {
        val s = assertNotNull(ResortStatusParser.parse(page(normalDay()), now, zone))
        assertEquals(23, s.lifts.size); assertEquals(22, s.openLifts)
        assertEquals(ResortStatus.LiftState(true, ResortStatus.Hours(510, 960)), s.lifts["lift:A1"])
        assertEquals(ResortStatus.State.CLOSED, s.state("lift:E5"))
        assertEquals(ResortStatus.State.OPEN, s.state("piste:1a"))
        assertEquals(ResortStatus.State.CLOSED, s.state("piste:41"))
        assertEquals(ResortStatus.State.PARTLY, s.state("piste:40a"))
        assertEquals(setOf("lift:E5", "piste:41"), s.closedGroups)
        assertEquals(Instant.parse("2026-12-23T00:20:00Z").epochSecond.toDouble(), s.updated)
    }

    @Test fun rejectsUnknownPages() {
        assertNull(ResortStatusParser.parse("<html>Wartung</html>", now, zone))
        assertNull(ResortStatusParser.parse(page(listOf(lift("A1", true))), now, zone))
        assertNull(ResortStatusParser.parse("", now, zone))
    }

    @Test fun oldStatusDoesNotCount() {
        val s = assertNotNull(ResortStatusParser.parse(page(normalDay()), now, zone)).copy(fetched = now, updated = now - 600)
        assertTrue(s.isFresh(now))
        assertFalse(s.copy(updated = now - 4 * 3600).isFresh(now))
        assertFalse(s.copy(updated = null, fetched = now - 4 * 3600).isFresh(now))
    }

    private fun bulletin(ratings: String) = """
        {"bulletins":[{"regions":[{"name":"Silvretta Ost","regionID":"AT-07-12"}],
        "validTime":{"startTime":"2026-12-22T16:00:00Z","endTime":"2026-12-23T16:00:00Z"},"dangerRatings":[$ratings]}]}
    """

    @Test fun avalancheLevelPerElevation() {
        val data = bulletin("""{"mainValue":"low","elevation":{"upperBound":"2000"},"validTimePeriod":"all_day"},{"mainValue":"moderate","elevation":{"lowerBound":"2000"},"validTimePeriod":"all_day"}""")
        val b = assertNotNull(AvalancheBulletin.parse(data, fetched = now))
        assertEquals(AvalancheBulletin.Level.MODERATE, b.highest)
        assertEquals("Stufe 2 (mäßig) über 2000 m, darunter 1", b.text)
        assertTrue(b.isValid(Instant.parse("2026-12-23T10:00:00Z").epochSecond.toDouble()))
        assertFalse(b.isValid(Instant.parse("2026-12-23T17:00:00Z").epochSecond.toDouble()))
        assertNull(AvalancheBulletin.parse(data, region = "AT-07-99", fetched = now))
    }

    @Test fun afternoonRiseCounts() {
        val data = bulletin("""{"mainValue":"moderate","validTimePeriod":"earlier"},{"mainValue":"considerable","validTimePeriod":"later"}""")
        assertEquals("Stufe 3 (erheblich)", AvalancheBulletin.parse(data, fetched = now)!!.text)
    }

    @Test fun routeAvoidsClosedLifts() {
        val resort = Fixtures.ischgl
        val net = SkiNetwork(resort)
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val goals = net.goalNodes("lift:B4")
        val normal = SkiRoute(net.route(start, goals, SkiNetwork.Ability.EXPERT)!!, resort, "")
        val used = normal.steps.first { it.kind == SkiRoute.Step.Kind.Lift }.key!!
        val other = SkiRoute(net.route(start, goals, SkiNetwork.Ability.EXPERT, setOf(used))!!, resort, "")
        assertFalse(other.steps.any { it.key == used })
        assertTrue(other.time >= normal.time)
        assertNull(net.route(start, goals, SkiNetwork.Ability.EXPERT, setOf("lift:A1", "lift:A2", "lift:A3")))
    }

    // Heimweg

    private val hours by lazy { LiftHours.parse(File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.hours.json").readText()) }

    private fun home(change: (Map<String, Int>) -> Map<String, Int> = { it }): WayHome {
        val resort = Fixtures.ischgl
        return WayHome(SkiNetwork(resort), resort, WayHome.Base.ISCHGL, change(hours.updated(null)), ability = SkiNetwork.Ability.INTERMEDIATE)
    }

    private fun top(key: String, r: Resort) = r.lifts.first { it.groupKey == key }.line.last()
    private fun bottom(key: String, r: Resort) = r.lifts.first { it.groupKey == key }.line.first()

    @Test fun fromTheTopOfPardatschgratYouCanSkiDown() {
        val a = assertNotNull(home().latestDeparture(top("lift:A2", Fixtures.ischgl)))
        assertTrue(a.latest > 15 * 3600 && a.latest < 17 * 3600, "${a.latest / 3600}")
        assertNull(a.criticalLift)
    }

    @Test fun fromSamnaunYouNeedALiftInTime() {
        val a = assertNotNull(home().latestDeparture(bottom("lift:M2", Fixtures.ischgl)))
        assertNotNull(a.criticalLift)
        assertTrue(a.latest > 13 * 3600 && a.latest < 16 * 3600, "${a.latest / 3600}")
        val b = assertNotNull(home { m -> m.mapValues { it.value - 60 } }.latestDeparture(bottom("lift:M2", Fixtures.ischgl)))
        assertTrue(b.latest < a.latest - 1800)
    }

    @Test fun noWayHomeWhenAllLiftsAreClosed() {
        val h = home { m -> m.mapValues { 0 } }
        assertNull(h.latestDeparture(bottom("lift:M2", Fixtures.ischgl)))
        assertNull(h.latestDeparture(GeoPoint(48.2, 16.4)))
    }

    @Test fun neverClaimsStrandedWithoutKnowing() = runBlocking {
        val resort = Fixtures.ischgl
        val net = SkiNetwork(resort)
        val noon = Instant.parse("2026-12-23T11:00:00Z").epochSecond.toDouble()
        suspend fun service(p: GeoPoint, status: ResortStatus? = null) = WayHomeService().also {
            it.update(p, resort, net, SkiNetwork.Ability.INTERMEDIATE, status, hours, noon, recording = false)
        }
        val h = home()
        var offNetwork = 0
        for (lift in resort.lifts.filter { it.length > 1500 }) {
            val a = lift.line.first(); val b = lift.line.last()
            val mid = GeoPoint((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2)
            if (h.isOnNetwork(mid)) continue
            offNetwork++
            val s = service(mid).state.value
            assertTrue(!s.isStranded && s.info == null, lift.title)
        }
        assertTrue(offNetwork > 0)
        val valley = WayHome.valleyStations(WayHome.Base.ISCHGL, resort).first()
        assertNull(service(valley).state.value.info)
        val closed = ResortStatus(noon, noon, hours.lifts.mapValues { ResortStatus.LiftState(false) }, emptyMap())
        val stranded = service(bottom("lift:M2", resort), closed).state.value
        assertTrue(stranded.isStranded && !stranded.needsHarderPistes)
        // Normaler Tag in Samnaun: Zeit und Lift
        val normal = service(bottom("lift:M2", resort)).state.value.info
        assertNotNull(normal?.lift)
        assertTrue(WayHome.valleyStations(WayHome.Base.ISCHGL, resort).isNotEmpty() && GeoMath.distance(valley, bottom("lift:A1", resort)) < 2000)
    }

    @Test fun closedLiftsOfTodayOverrideTheUsualHours() {
        val hours = LiftHours("2026-12-23", "", mapOf("lift:A1" to listOf(510, 960), "lift:B1" to listOf(540, 960)))
        val status = ResortStatus(now, null, mapOf("lift:A1" to ResortStatus.LiftState(false), "lift:B1" to ResortStatus.LiftState(true, ResortStatus.Hours(540, 900))), emptyMap())
        assertEquals(mapOf("lift:A1" to 0, "lift:B1" to 900), hours.updated(status))
        assertEquals(mapOf("lift:A1" to 960, "lift:B1" to 960), hours.updated(null))
    }

    /** Auch kurz nach der spätesten Zeit kommt noch eine Erinnerung (iOS 4.45). */
    @kotlin.test.Test fun reminderAlsoComesWhenItIsAlreadyTight() {
        val latest = 1_800_000_000.0
        val info = WayHomeService.Info(latest, com.greg.skitracker.core.routing.WayHome.Base.ISCHGL, "Höllbodenbahn", true)
        kotlin.test.assertNull(WayHomeService.reminder(info, latest - 45 * 60))
        kotlin.test.assertTrue(WayHomeService.reminder(info, latest - 20 * 60)!!.startsWith("Fahr spätestens um"))
        kotlin.test.assertEquals("Fahr jetzt gleich los: Höllbodenbahn ist für den Weg nach Ischgl schon knapp.", WayHomeService.reminder(info, latest + 5 * 60))
        kotlin.test.assertNull(WayHomeService.reminder(info, latest + 25 * 60))
        kotlin.test.assertNull(WayHomeService.reminder(info.copy(lift = null), latest))
    }
}
