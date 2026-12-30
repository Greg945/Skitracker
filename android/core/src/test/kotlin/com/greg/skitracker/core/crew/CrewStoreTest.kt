package com.greg.skitracker.core.crew

import kotlinx.coroutines.runBlocking
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Crew-Speicher: Name, Farbe, eigene Werte und die Wahl zum Beispielfreund bleiben erhalten. */
class CrewStoreTest {
    @Test
    fun persistsProfileAndStats() = runBlocking {
        val file = Files.createTempFile("crew", ".json").toFile().apply { delete() }
        val store = CrewStore(file, this) { 1_000.0 }
        var changes = 0
        store.onProfileChanged = { changes++ }
        assertTrue(store.showsDemo(hasFriends = false))
        assertFalse(store.showsDemo(hasFriends = true))   // von selbst aus in einer echten Crew
        store.setName("Greg")
        store.setColor(CrewStore.PALETTE[2])
        store.setShowDemoFriend(true)
        assertTrue(store.showsDemo(hasFriends = true))    // bewusst eingeschaltet
        store.setStats(CrewStats(2026, runs = 9))
        store.setStats(CrewStats(2026, runs = 9))          // gleich: keine Änderung
        store.setSharesStats(false)
        assertTrue(store.state.value.sharesPhoto)
        store.setSharesPhoto(false)
        assertEquals(4, changes)

        val s = CrewStore(file, this) { 1_000.0 }.state.value
        assertEquals("Greg", s.myName)
        assertEquals(CrewStore.PALETTE[2], s.myColor)
        assertEquals(9, s.stats?.runs)
        assertFalse(s.sharesStats)
        assertFalse(s.sharesPhoto)
        assertEquals(true, s.demoChoice)
        file.delete()
        Unit
    }
}
