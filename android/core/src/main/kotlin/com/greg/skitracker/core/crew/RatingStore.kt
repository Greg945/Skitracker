package com.greg.skitracker.core.crew

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** Deine eigenen Bewertungen (wie `RatingStore.swift`), gespeichert als `ratings.json`. Die der Freunde liegen in [CrewLive]. */
class RatingStore(private val file: File?, private val now: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    @Serializable
    data class State(
        val book: RatingBook = RatingBook(),
        /** Ob deine Crew deine Bewertungen sieht. */
        val isShared: Boolean = true,
    )

    private val _state = MutableStateFlow(
        file?.let { runCatching { json.decodeFromString(State.serializer(), it.readText()) }.getOrNull() } ?: State(),
    )
    val state: StateFlow<State> = _state.asStateFlow()
    val book: RatingBook get() = _state.value.book

    @Volatile var onChanged: (() -> Unit)? = null

    /** Was die Crew sehen darf; null = nichts. */
    val shared: RatingBook? get() = _state.value.let { if (it.isShared) it.book.shared(now()) else null }

    fun setShared(on: Boolean) = change { it.copy(isShared = on) }

    /** Nur die Sterne; Eigenschaften und Kommentar bleiben. */
    fun rate(key: String, stars: Int) {
        val old = book.ratings[key]
        if (old?.stars != stars) rate(key, stars, old?.tags.orEmpty(), old?.note)
    }

    fun rate(key: String, stars: Int, tags: Collection<PisteRating.Tag>, note: String?) =
        changeBook { it.copy(ratings = it.ratings + (key to PisteRating.of(stars, tags, note, now()))) }

    fun removeRating(key: String) = changeBook { it.copy(ratings = it.ratings - key) }

    /** null nimmt die Meldung zurück. */
    fun report(key: String, condition: PisteReport.Condition?) = changeBook {
        it.copy(reports = if (condition == null) it.reports - key else it.reports + (key to PisteReport.of(condition, now())))
    }

    /** Aus einem Backup; gibt zurück, wie viele Bewertungen dazukamen. */
    fun merge(other: RatingBook): Int {
        var count = 0
        changeBook { b -> b.merging(other).let { (merged, n) -> count = n; merged } }
        return count
    }

    private fun changeBook(edit: (RatingBook) -> RatingBook) = change { it.copy(book = edit(it.book)) }

    private fun change(edit: (State) -> State) {
        synchronized(this) {
            val old = _state.value
            val new = edit(old)
            if (new == old) return
            _state.value = new
            save(new)
        }
        onChanged?.invoke()
    }

    private fun save(s: State) {
        val f = file ?: return
        runCatching {
            f.parentFile?.mkdirs()
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(json.encodeToString(State.serializer(), s))
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    private companion object {
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    }
}
