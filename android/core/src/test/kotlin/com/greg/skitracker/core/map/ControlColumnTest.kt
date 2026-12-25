package com.greg.skitracker.core.map

import kotlin.test.Test
import kotlin.test.assertEquals

class ControlColumnTest {
    /** Unter der Tafel darf kein halber Knopf hervorschauen, einer bleibt aber immer. */
    @Test
    fun onlyWholeButtonsCount() {
        for ((height, expected) in listOf(-40.0 to 1, 0.0 to 1, 60.0 to 1, 104.0 to 1, 105.0 to 2, 158.0 to 3, 211.0 to 4)) {
            assertEquals(expected, ControlColumn.capacity(height), "$height")
        }
        assertEquals(Int.MAX_VALUE, ControlColumn.capacity(Double.POSITIVE_INFINITY))
    }
}
