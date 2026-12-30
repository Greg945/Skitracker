package com.greg.skitracker.core.store

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class DayValueCacheTest {
    private val day = DayRecord(id = "A", startDate = 1.0, isActive = false, segmentsVersion = 3)

    @Test
    fun keepsValueForTheSameDays() {
        val cache = DayValueCache()
        cache.put("totals", listOf(day), 7)
        assertEquals(7, cache.get<Int>("totals", listOf(day.copy())))
        assertNull(cache.get<Int>("technique", listOf(day)))
    }

    /** Eine Korrektur von Hand ändert weder ID noch Erkennungs-Version, der alte Wert darf trotzdem nicht bleiben. */
    @Test
    fun everyChangeOfADayInvalidates() {
        val cache = DayValueCache()
        cache.put("totals", listOf(day), 7)
        assertNull(cache.get<Int>("totals", listOf(day.copy(descent = 100.0))))
        assertNull(cache.get<Int>("totals", listOf(day.copy(trackingMode = "walkingTest"))))
        assertNull(cache.get<Int>("totals", listOf(day, day.copy(id = "B"))))
        assertNull(cache.get<Int>("totals", emptyList()))
    }

    @Test
    fun dropsTheOldestBeyondCapacity() {
        val cache = DayValueCache(capacity = 2)
        for (name in listOf("a", "b", "a", "c")) cache.put(name, listOf(day), name)
        assertNull(cache.get<String>("b", listOf(day)))
        assertEquals("a", cache.get<String>("a", listOf(day)))
        assertEquals("c", cache.get<String>("c", listOf(day)))
    }
}
