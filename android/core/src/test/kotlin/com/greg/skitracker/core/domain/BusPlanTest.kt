package com.greg.skitracker.core.domain

import java.io.File
import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BusPlanTest {
    private val plan = BusPlan.parse(File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.bus.json").readText())
    private val valley = "Ischgl Silvrettabahn"
    private val village = "Galtür Dorfplatz"

    private fun departures(from: String, to: String, day: String) =
        plan.journeys(from, to, LocalDate.parse(day)).map { "${it.line} ${BusPlan.clock(it.departure)}-${BusPlan.clock(it.arrival)}" }

    @Test fun fileIsConsistent() {
        val days = java.time.temporal.ChronoUnit.DAYS.between(LocalDate.parse(plan.start), LocalDate.parse(plan.end)).toInt() + 1
        assertTrue(plan.services.values.all { it.length == days })
        assertEquals(192, plan.trips.size)
        for (t in plan.trips) {
            assertTrue(t.service in plan.services)
            assertTrue(t.calls.all { it[0] in plan.stops.indices })
            assertTrue(t.calls.zipWithNext().all { (a, b) -> a[1] < b[1] }, "Zeiten steigen: $t")
        }
        assertTrue(plan.stops.any { it.name == plan.valley })
    }

    /** Stichproben aus den PDFs: Kurse 151 und 197 der Linie 12, 125 der Linie 260. */
    @Test fun matchesPrintedPlan() {
        val list = departures(valley, village, "2027-01-02")
        assertTrue("12 13:52-14:05" in list)
        assertTrue("12 17:22-17:35" in list)
        assertTrue("260 13:07-13:23" in list)
        assertEquals("260 20:37-20:53", list.last())
    }

    @Test fun serviceDays() {
        // Kurs 109 (ab Außertschafein 8:50, nicht samstags) fährt zeitgleich mit 107: eine Zeile
        assertEquals(1, departures("Galtür Tschafein", village, "2027-01-02").count { it.startsWith("12 08:51") })
        assertEquals(1, departures("Galtür Tschafein", village, "2027-01-03").count { it.startsWith("12 08:51") })
        // 260 Kurs 108 nur an Schultagen, Kurs 106 nur an schulfreien Tagen
        assertTrue("260 06:13-06:31" in departures("Galtür Wirl/Birkhahnbahn", "Ischgl Silvrettabahn", "2027-01-07"))
        assertTrue("260 06:10-06:28" in departures("Galtür Wirl/Birkhahnbahn", "Ischgl Silvrettabahn", "2027-01-05"))
        assertTrue(departures("Galtür Wirl/Birkhahnbahn", "Ischgl Silvrettabahn", "2027-01-07").none { it.startsWith("260 06:10") })
    }

    @Test fun nightBusOnlyLetsPeopleOut() {
        assertTrue("12 20:05-20:10" in departures("Galtür Wirl/Birkhahnbahn", village, "2027-01-06"))
        assertTrue(departures(village, "Galtür Tschafein", "2027-01-06").none { it.startsWith("12 20:") })
        assertTrue(departures("Galtür Wirl/Birkhahnbahn", village, "2027-01-07").none { it.startsWith("12 20:") })
    }

    @Test fun outsideTheSeason() {
        assertTrue(departures(valley, village, "2027-05-03").isEmpty())
        assertTrue(departures(valley, "Nirgendwo", "2027-01-02").isEmpty())
    }

    @Test fun wholeTimetable() {
        assertEquals(listOf("12", "260"), plan.lines)
        assertEquals("Galtür", plan.destination("12", true))
        assertEquals("Ischgl", plan.destination("12", false))
        assertEquals("Landeck", plan.destination("260", false))
        for (line in plan.lines) for (up in listOf(true, false)) {
            val table = plan.timetable(line, up, LocalDate.parse("2027-01-02"))
            assertTrue(table.trips.isNotEmpty() && table.trips.all { it.size == table.stops.size })
            // In jeder Spalte steigen die Zeiten, in jeder Zeile stehen die Fahrten nacheinander.
            for (trip in table.trips) trip.filterNotNull().let { assertEquals(it.sorted(), it) }
            for (row in table.stops.indices) table.trips.mapNotNull { it[row] }.let { assertEquals(it.sorted(), it, "$line ${table.stops[row]}") }
        }
        assertTrue(plan.timetable("12", true, LocalDate.parse("2026-06-01")).trips.isEmpty())
    }

    @Test fun nearestStop() {
        assertEquals(village, plan.nearestStop(GeoPoint(46.9684, 10.1873))?.name)
        assertNull(plan.nearestStop(GeoPoint(48.1, 11.5)))
    }
}
