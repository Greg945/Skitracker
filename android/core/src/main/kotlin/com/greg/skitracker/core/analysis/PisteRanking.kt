package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.ElevationModel

/** Alle Pisten mit Nummer im Vergleich, aus ihren Höhenprofilen (wie `PisteRanking.swift`). Eigene Fahrten braucht es dafür nicht. */
class PisteRanking(resort: Resort, terrain: ElevationModel?) {
    data class Entry(
        val key: String,
        val ref: String,
        val title: String,
        val difficulty: PisteDifficulty,
        /** Längste durchgehende Abfahrt. */
        val profile: PisteProfile,
        /** Steilstes Stück über alle Stränge, Prozent auf 100 m. */
        val steepest: Double,
    ) {
        val flatLength: Double get() = profile.flat?.let { it.endInclusive - it.start } ?: 0.0
        val drop: Double get() = profile.top - profile.bottom
    }

    enum class Order { STEEPEST, LONGEST, DROP, NO_FLAT }

    val entries: List<Entry>

    init {
        val ways = resort.pistes.groupBy { it.groupKey }
        entries = PisteCollection.numberedPistes(resort).mapNotNull { (key, piste) ->
            val profiles = PisteProfile.all(ways[key].orEmpty(), terrain)
            val main = profiles.firstOrNull() ?: return@mapNotNull null
            Entry(key, piste.ref ?: "", piste.title, piste.difficulty, main, profiles.maxOf { it.steepest })
        }
    }

    /** [Order.NO_FLAT]: nur Pisten ohne Flachstück, die längsten zuerst (fürs Snowboard). */
    fun sorted(order: Order, level: PisteCollection.Level? = null): List<Entry> = entries
        .filter { (level == null || PisteCollection.Level.of(it.difficulty) == level) && (order != Order.NO_FLAT || it.profile.flat == null) }
        .sortedWith { a, b ->
            value(b, order).compareTo(value(a, order)).takeIf { it != 0 } ?: PisteCollection.naturalCompare(a.ref, b.ref)
        }

    private fun value(e: Entry, order: Order) = when (order) {
        Order.STEEPEST -> e.steepest
        Order.LONGEST, Order.NO_FLAT -> e.profile.length
        Order.DROP -> e.drop
    }
}
