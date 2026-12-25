package com.greg.skitracker.core.crew

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.backup.BackupFile
import kotlinx.serialization.json.Json
import java.nio.file.Files
import java.time.LocalDate
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Pisten-Bewertungen: Format, Zusammenzählen, Tipps, Speicher und Backup (wie `PisteRatingTests.swift`). */
class PisteRatingTest {
    private val noon = LocalDate.of(2026, 12, 25).atTime(12, 0).atZone(ZoneId.systemDefault()).toEpochSecond().toDouble()

    private fun book(vararg ratings: Pair<String, Int>, tags: List<PisteRating.Tag> = emptyList()) =
        RatingBook(ratings.associate { (key, stars) -> key to PisteRating.of(stars, tags, at = noon) })

    private fun crew(me: RatingBook, vararg friends: RatingBook) = CrewRatings(
        listOf(CrewRatings.Rater(CrewRatings.ME, "Greg", "#000000") to me) +
            friends.mapIndexed { i, b -> CrewRatings.Rater("f$i", "Freund $i", "#000000") to b },
    )

    private fun decode(json: String) = Json.decodeFromString(RatingBook.serializer(), json)

    /** Beispiel aus docs/formats.md */
    @Test
    fun readsAndWritesTheSharedFormat() {
        val json = """{"ratings":{"piste:1":{"g":["view","wide"],"n":"Früh am besten","s":5,"t":1797940800}},"reports":{"piste:1":{"c":"icy","t":1797940800}}}"""
        val book = decode(json)
        val r = book.ratings.getValue("piste:1")
        assertEquals(5, r.stars)
        assertEquals(listOf(PisteRating.Tag.VIEW, PisteRating.Tag.WIDE), r.tags)
        assertEquals("Früh am besten", r.note)
        assertEquals(PisteReport.Condition.ICY, book.reports["piste:1"]?.condition)
        assertEquals(json, Json.encodeToString(RatingBook.serializer(), book))
    }

    @Test
    fun toleratesNewerAndBrokenData() {
        val book = decode("""{"ratings":{"a":{"s":4,"g":["view","neu"],"t":1},"b":{"s":9,"t":1},"c":"?","d":{"s":3}},"reports":{"a":{"c":"lava","t":1}},"mehr":1}""")
        assertEquals(setOf("a", "d"), book.ratings.keys)
        assertEquals(listOf(PisteRating.Tag.VIEW), book.ratings["a"]?.tags)
        assertTrue(book.reports.isEmpty())
        assertTrue(decode("{}").isEmpty)
    }

    @Test
    fun notesAreShortSingleLines() {
        assertEquals("früh am Morgen", PisteRating.clean("  früh \n\n am   Morgen "))
        assertNull(PisteRating.clean(" \n "))
        assertEquals(100, PisteRating.clean("a".repeat(500))?.length)
        assertTrue(PisteRating.clean("👨‍👩‍👧‍👦".repeat(100))!!.toByteArray().size <= PisteRating.MAX_NOTE_BYTES)
    }

    @Test
    fun conditionCountsOnlyToday() {
        val icy = PisteReport.Condition.ICY
        assertTrue(PisteReport.of(icy, noon - 3600).isCurrent(noon))
        assertFalse(PisteReport.of(icy, noon - 24 * 3600).isCurrent(noon))
        assertFalse(PisteReport.of(icy, noon + 5 * 3600).isCurrent(noon))
        val old = RatingBook(reports = mapOf("a" to PisteReport.of(icy, noon - 24 * 3600)))
        assertNull(old.shared(noon))
        val both = old.copy(reports = old.reports + ("b" to PisteReport.of(PisteReport.Condition.POWDER, noon - 60)))
        assertEquals(setOf("b"), both.shared(noon)?.reports?.keys)
        assertTrue(crew(both).reports("a", noon).isEmpty())
        assertEquals(listOf(PisteReport.Condition.POWDER), crew(both).reports("b", noon).map { it.report.condition })
    }

    @Test
    fun averagesAndRanksTheCrew() {
        val wide = PisteRating.Tag.WIDE
        val view = PisteRating.Tag.VIEW
        val all = crew(book("a" to 3, "b" to 5), book("a" to 4, "c" to 5, tags = listOf(wide)), book("c" to 5, "a" to 5, tags = listOf(wide, view)))
        val a = assertNotNull(all.summary("a"))
        assertEquals(4.0, a.average)
        assertEquals(3, a.count)
        assertEquals(listOf(wide, view), a.tags)
        assertNull(all.summary("x"))
        assertEquals(listOf("c", "b", "a"), all.ranking().map { it.key })   // gleicher Schnitt: mehr Stimmen zuerst
        assertTrue(all.entries("a").first().rater.isMe)
    }

    @Test
    fun tipsAreLikedByFriendsAndNewToMe() {
        val all = crew(book("d" to 2, "e" to 5), book("a" to 5, "b" to 3, "c" to 5, "d" to 5), book("a" to 4, "b" to 4))
        assertEquals(listOf("a"), all.tips(setOf("a", "b", "d", "e")).map { it.key })
        assertTrue(crew(book("a" to 5)).tips(setOf("a")).isEmpty())
    }

    @Test
    fun alexRatesOnlyRealPistes() {
        val book = DemoFriend.ratings(noon)
        assertTrue(book.ratings.size >= 10)
        assertTrue(PisteCollection.numberedPistes(Fixtures.ischgl).keys.containsAll(book.ratings.keys))
        assertTrue(book.reports.isEmpty())
    }

    @Test
    fun storeKeepsRatingsAndReportsChanges() {
        val dir = Files.createTempDirectory("ratings").toFile()
        try {
            val file = dir.resolve("ratings.json")
            val store = RatingStore(file)
            var changes = 0
            store.onChanged = { changes++ }
            store.rate("a", 4, listOf(PisteRating.Tag.VIEW), "gut")
            store.rate("a", 5)
            store.rate("a", 5)
            assertEquals(2, changes)
            assertEquals("gut", store.book.ratings["a"]?.note)
            assertEquals(listOf(PisteRating.Tag.VIEW), store.book.ratings["a"]?.tags)
            store.report("a", PisteReport.Condition.ICY)
            store.setShared(false)
            assertNull(store.shared)
            assertEquals(4, changes)
            val again = RatingStore(file)
            assertEquals(store.state.value, again.state.value)
            again.report("a", null)
            again.removeRating("a")
            assertTrue(again.book.isEmpty)
        } finally { dir.deleteRecursively() }
    }

    @Test
    fun backupCarriesRatingsAndKeepsTheNewer() {
        val old = RatingStore(null) { noon }
        old.rate("a", 2)
        old.rate("b", 4)
        val text = BackupFile(1, noon, "test", emptyList(), old.book).encode()
        val new = RatingStore(null) { noon + 60 }
        new.rate("a", 5)
        val read = assertNotNull(BackupFile.decode(text).ratings)
        assertEquals(1, new.merge(read))
        assertEquals(5, new.book.ratings["a"]?.stars)
        assertEquals(4, new.book.ratings["b"]?.stars)
        assertEquals(0, new.merge(read))
        // Ohne Bewertungen bleibt das Backup wie bisher
        assertFalse("ratings" in BackupFile(1, noon, "test", emptyList(), RatingBook()).encode())
    }
}
