package com.greg.skitracker.core.store

/**
 * Merkt sich Werte, die aus gespeicherten Skitagen berechnet wurden (Summen, Technik, Reliefs), damit „Verlauf“, „Berg“ und „Profil“
 * beim Öffnen sofort gefüllt sind. Ein Wert gilt nur für genau dieselben Tage: Jede Änderung an einem [DayRecord] macht ihn ungültig.
 */
class DayValueCache(private val capacity: Int = 12) {
    private class Entry(val days: List<DayRecord>, val value: Any)

    private val entries = LinkedHashMap<Any, Entry>()

    /** Der Wert zu [name], falls er aus genau diesen Tagen stammt. Unter einem Namen liegt immer derselbe Typ. */
    @Suppress("UNCHECKED_CAST")
    @Synchronized
    fun <T : Any> get(name: Any, days: List<DayRecord>): T? = entries[name]?.takeIf { it.days == days }?.value as T?

    @Synchronized
    fun put(name: Any, days: List<DayRecord>, value: Any) {
        entries.remove(name)
        entries[name] = Entry(days, value)
        while (entries.size > capacity) entries.remove(entries.keys.first())
    }
}
