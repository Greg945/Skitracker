package com.greg.skitracker.core.routing

import java.text.Normalizer

/** Zielsuche der Navi: Wer „1“ tippt, meint Piste 1 und nicht die 21. Rein und ohne Netz. */
object GoalSearch {
    /**
     * Passt der Titel, und wie gut? Kleiner ist besser, null = passt nicht.
     * 0 = Nummer genau getroffen, 1 = ein Wort beginnt so, 2 = steht irgendwo drin.
     */
    fun rank(title: String, query: String): Int? {
        val q = fold(query)
        val t = fold(title)
        if (q.isEmpty()) return 0
        val words = t.split(NO_WORD).filter { it.isNotEmpty() }
        return when {
            q in words -> 0
            t.startsWith(q) || words.any { it.startsWith(q) } -> 1
            q in t -> 2
            else -> null
        }
    }

    /** Treffer, die besten zuerst; bei gleicher Güte bleibt die Reihenfolge. */
    fun <T> matches(all: List<T>, query: String, title: (T) -> String): List<T> =
        all.mapNotNull { item -> rank(title(item), query)?.let { it to item } }.sortedBy { it.first }.map { it.second }

    /** Klein, ohne Umlaut-Punkte und Akzente, ohne Leerraum außen. */
    private fun fold(text: String): String =
        Normalizer.normalize(text.trim().lowercase(), Normalizer.Form.NFD).replace(MARKS, "")

    private val MARKS = Regex("\\p{Mn}+")
    private val NO_WORD = Regex("[^\\p{L}\\p{N}]+")
}
