package com.greg.skitracker.core.safety

import com.greg.skitracker.core.store.StorageSpace

/** „Startklar?“ (wie iOS 4.66): Ob ein Skitag morgen vollständig aufgezeichnet würde. Reine Bewertung, die Werte sammelt die Ansicht. */
class ReadinessCheck(i: Input) {
    enum class Location { DENIED, WHEN_IN_USE, ALWAYS }

    data class Input(
        val location: Location = Location.ALWAYS,
        val preciseLocation: Boolean = true,
        val notifications: Boolean = true,
        /** Bytes; null = unbekannt. */
        val freeSpace: Long? = null,
        /** 0–1; null = unbekannt. */
        val battery: Double? = null,
        val isCharging: Boolean = false,
        val lowPowerMode: Boolean = false,
        /** Android darf die App zum Stromsparen beenden. */
        val batteryOptimized: Boolean = false,
        val replayMode: Boolean = false,
        val walkingTest: Boolean = false,
        val hasMap: Boolean = true,
        /** Es gibt Skitage und die letzte Kopie außerhalb des Handys ist zu alt. */
        val needsExport: Boolean = false,
    )

    enum class Level { GOOD, HINT, PROBLEM }

    enum class Topic { LOCATION, MODE, STORAGE, MAP, BATTERY, OPTIMIZATION, NOTIFICATIONS, RESTART, BACKUP }

    data class Item(val topic: Topic, val level: Level)

    /** Immer alle Punkte: Probleme zuerst, dann Hinweise. Innerhalb einer Stufe bleibt die Reihenfolge der Themen. */
    val items: List<Item> = Topic.entries.map { Item(it, level(it, i)) }.sortedByDescending { it.level }

    val worst: Level get() = items.maxOf { it.level }

    private fun level(topic: Topic, i: Input): Level = when (topic) {
        Topic.LOCATION -> if (i.location == Location.DENIED || !i.preciseLocation) Level.PROBLEM else Level.GOOD
        Topic.MODE -> if (i.replayMode || i.walkingTest) Level.PROBLEM else Level.GOOD
        Topic.STORAGE -> when {
            i.freeSpace == null || i.freeSpace >= StorageSpace.LOW -> Level.GOOD
            i.freeSpace < StorageSpace.CRITICAL -> Level.PROBLEM
            else -> Level.HINT
        }
        Topic.MAP -> if (i.hasMap) Level.GOOD else Level.PROBLEM
        Topic.BATTERY -> hintIf(!i.isCharging && ((i.battery ?: 1.0) < LOW_BATTERY || i.lowPowerMode))
        Topic.OPTIMIZATION -> hintIf(i.batteryOptimized)
        Topic.NOTIFICATIONS -> hintIf(!i.notifications)
        Topic.RESTART -> hintIf(i.location != Location.ALWAYS)
        Topic.BACKUP -> hintIf(i.needsExport)
    }

    private fun hintIf(bad: Boolean) = if (bad) Level.HINT else Level.GOOD

    companion object {
        /** Reicht bei Kälte kaum für einen Skitag. */
        const val LOW_BATTERY = 0.7
    }
}
