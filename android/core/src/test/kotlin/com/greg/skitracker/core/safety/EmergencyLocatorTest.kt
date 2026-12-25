package com.greg.skitracker.core.safety

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Wie `EmergencyLocatorTests.swift`. */
class EmergencyLocatorTest {
    private val resort = Fixtures.ischgl
    private val locator = EmergencyLocator(resort)

    @Test fun describesPisteAndStation() {
        val piste = resort.pistes.first { !it.isArea && !it.ref.isNullOrEmpty() && it.line.size > 10 }
        assertTrue(locator.place(piste.line[piste.line.size / 2]).piste?.startsWith("Auf Piste") == true)
        val lift = resort.lifts.first { it.line.size >= 2 }
        assertTrue(locator.place(lift.line[0]).station?.startsWith("Bei der ") == true)
        assertEquals(EmergencyLocator.Place(), locator.place(GeoPoint(48.2, 16.37)))
    }

    @Test fun responsiblePisteRescueComesFirst() {
        val region = resort.manifest.regions!!.first()
        val swiss = resort.lifts.first { region.contains(it) && it.line.size >= 2 }
        assertEquals(region.id, locator.contacts(locator.place(swiss.line[0])).first().region)
        assertNull(locator.contacts(null).first().region)
        for (c in locator.contacts(null)) assertTrue(c.dial.isNotEmpty())
    }

    @Test fun formatsCoordinates() {
        val p = GeoPoint(46.98065, 10.31652)
        assertEquals("46.98065, 10.31652", EmergencyLocator.decimal(p))
        assertEquals("46° 58′ 50,3″ N, 10° 18′ 59,5″ O", EmergencyLocator.degrees(p))
        assertEquals("nördlich", EmergencyLocator.direction(0.0))
        assertEquals("nördlich", EmergencyLocator.direction(350.0))
        assertEquals("südwestlich", EmergencyLocator.direction(225.0))
    }
}
