package com.greg.skitracker.core.store

/** Freier Speicher am Handy (wie iOS 4.48). Ist er voll, lässt sich ein Skitag nicht mehr sichern. */
object StorageSpace {
    /** Darunter warnt „Heute“, Bytes. */
    const val LOW = 300_000_000L
    /** Darunter werden keine Rohdaten mehr mitgeschrieben, der Platz gehört dem Skitag selbst, Bytes. */
    const val CRITICAL = 100_000_000L

    /** Hinweis für „Heute“, null = genug Platz oder unbekannt. */
    fun warning(available: Long?): String? {
        if (available == null || available >= LOW) return null
        val size = "${available / 1_000_000} MB"
        return if (available < CRITICAL) "Nur noch $size Speicher frei. Lösche etwas, sonst lässt sich der Skitag nicht sichern. Rohdaten werden nicht mitgeschrieben."
        else "Nur noch $size Speicher frei. Schaff vor dem Skitag etwas Platz."
    }
}
