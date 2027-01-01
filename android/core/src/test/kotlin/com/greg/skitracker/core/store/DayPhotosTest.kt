package com.greg.skitracker.core.store

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DayPhotosTest {
    private val root = Files.createTempDirectory("photos").toFile()
    private val store = DayStore(root)
    private val photos = DayPhotos(root)

    @Test fun sortsByTimeAndDisappearsWithTheDay() {
        val day = store.startDay(1_000.0)
        assertTrue(photos.add(day.id, 1_500.25) { it.writeText("b") })
        assertTrue(photos.add(day.id, 1_200.0) { it.writeText("a") })
        assertTrue(photos.add(day.id, 1_500.25) { it.writeText("c") })
        assertEquals(listOf("a", "b", "c"), photos.of(day.id).map { it.file.readText() })
        assertEquals(1_500.25, photos.of(day.id).last().time)
        photos.delete(photos.of(day.id).first())
        assertEquals(2, photos.of(day.id).size)
        assertEquals(listOf(day.id), DayStore(root).allDays().map { it.id }, "der Ordner stört beim Laden nicht")
        store.delete(day)
        assertTrue(photos.of(day.id).isEmpty())
        assertFalse(photos.add(day.id, 1.0) { it.writeText("x") }, "kein Ordner ohne Tag")
    }

    @Test fun keepsNothingOfAFailedOrSurplusPhoto() {
        val day = store.startDay(1_000.0)
        assertFalse(photos.add(day.id, 1.0) { it.writeText("halb"); error("voll") })
        assertTrue(photos.of(day.id).isEmpty())
        repeat(DayPhotos.LIMIT) { assertTrue(photos.add(day.id, it.toDouble()) { f -> f.writeText("x") }) }
        assertFalse(photos.add(day.id, 99.0) { it.writeText("x") })
        assertEquals(0, photos.room(day.id))
    }

    @Test fun hasNoPlaceOutsideRides() {
        val run = Segment(SegmentKind.RUN, 10.0, 20.0, 0, 1)
        assertNull(DayPhotos.place(5.0, listOf(run), emptyList(), null))
        assertNull(DayPhotos.place(15.0, listOf(run), emptyList(), null))
    }
}
