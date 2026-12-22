package com.greg.skitracker.core.crew

import kotlinx.coroutines.runBlocking
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse

/** Crew-Speicher: Name, Farbe und Freunde bleiben erhalten; ein neuer Stand ersetzt den alten. */
class CrewStoreTest {
    @Test
    fun persistsAndReplacesFriendCards() = runBlocking {
        val file = Files.createTempFile("crew", ".json").toFile().apply { delete() }
        val store = CrewStore(file, this) { 1_000.0 }
        store.setName("Greg")
        store.setColor(CrewStore.PALETTE[2])
        store.setShowDemoFriend(false)
        val card = CrewCard.create("Mia", "#0E9F73", 900.0, "ischgl").copy(runs = 3, isDemo = true)
        store.importCard(card.encoded())
        store.importCard(card.copy(runs = 9).encoded())
        assertEquals(1, store.state.value.friends.size)
        assertEquals(9, store.state.value.friends[0].runs)
        assertFalse(store.state.value.friends[0].isDemo)

        val reopened = CrewStore(file, this) { 1_000.0 }
        val s = reopened.state.value
        assertEquals("Greg", s.myName)
        assertEquals(CrewStore.PALETTE[2], s.myColor)
        assertFalse(s.showDemoFriend)
        assertEquals(store.state.value.myID, s.myID)
        assertEquals("Mia", s.friends.single().name)
        reopened.remove(s.friends.single())
        assertEquals(0, reopened.state.value.friends.size)
        file.delete()
        Unit
    }
}
