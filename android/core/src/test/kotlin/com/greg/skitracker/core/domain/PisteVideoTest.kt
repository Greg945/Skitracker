package com.greg.skitracker.core.domain

import com.greg.skitracker.core.Fixtures
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Pisten-Videos im Skigebiets-Paket: Datei lesbar, Nummern echt, Ausschnitte sinnvoll (wie `PisteVideoTests`). */
class PisteVideoTest {
    private fun video(start: Int = 10, end: Int? = 70, id: String = "KEMhC2udgIg") =
        PisteVideo("14a", id, start, end, PisteVideo.Coverage.FULL, "T", "C")

    @Test
    fun bundledCatalogMatchesPistes() {
        val dir = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl")
        val catalog = PisteVideoCatalog.parse(File(dir, "ischgl.videos.json").readText())
        assertEquals(1, catalog.format)
        assertTrue(catalog.videos.isNotEmpty())
        assertEquals(catalog.videos.size, catalog.videos.map { it.ref }.toSet().size, "jede Piste höchstens einmal")
        for (v in catalog.videos) {
            assertTrue(v.isValid, v.ref)
            assertNotNull(Fixtures.ischgl.pisteForGroup("piste:${v.ref}"), "Piste ${v.ref} gibt es nicht")
            assertTrue(v.title.isNotEmpty() && v.channel.isNotEmpty(), v.ref)
        }
    }

    @Test
    fun lookupUsesGroupKey() {
        val catalog = PisteVideoCatalog(1, "2026-12-22", listOf(video()))
        assertNotNull(catalog.video("piste:14a"))
        assertNull(catalog.video("piste:14"))
        assertNull(catalog.video("lift:14a"))
    }

    @Test
    fun rejectsBrokenEntries() {
        assertTrue(video().isValid)
        assertTrue(video(end = null).isValid)
        assertFalse(video(start = 70, end = 70).isValid)
        assertFalse(video(start = -1).isValid)
        assertFalse(video(id = "x');alert(1)").isValid)
        assertNull(PisteVideoCatalog(1, "", listOf(video(id = "kaputt"))).video("piste:14a"))
    }

    @Test
    fun clipBounds() {
        assertEquals(60.0, video().duration)
        assertNull(video(end = null).duration)
        assertEquals("https://www.youtube.com/watch?v=KEMhC2udgIg&t=10s", video().watchURL)
        assertTrue(video().playerHtml("https://a.b").contains("START=10, END=70"))
        assertTrue(video(end = null).playerHtml("https://a.b").contains("END=null"))
    }
}
