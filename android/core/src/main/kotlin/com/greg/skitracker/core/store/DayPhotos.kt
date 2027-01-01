package com.greg.skitracker.core.store

import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File

/**
 * Fotos eines Skitags als Dateien im Ordner des Tages (`days/<id>/photos/<Aufnahmezeit in ms>-<Nr>.jpg`), nur auf diesem Handy.
 * Wird der Tag gelöscht, verschwinden sie mit ihm. Nicht im Backup, sonst würde es riesig.
 */
class DayPhotos(root: File) {
    data class Photo(val file: File, /** Aufnahmezeit */ val time: Time)

    private val daysDir = File(root, "days")
    private val _revision = MutableStateFlow(0)
    /** Steigt bei jeder Änderung, damit Ansichten neu lesen. */
    val revision: StateFlow<Int> = _revision.asStateFlow()

    private fun dir(dayID: String) = File(File(daysDir, dayID.uppercase()), "photos")

    /** Die Fotos des Tages, das älteste zuerst. */
    fun of(dayID: String): List<Photo> = dir(dayID).listFiles().orEmpty().mapNotNull { f ->
        if (f.extension != "jpg") null else f.name.substringBefore('-').toLongOrNull()?.let { Photo(f, it / 1000.0) }
    }.sortedWith(compareBy({ it.time }, { it.file.name }))

    /** Freie Plätze bis [LIMIT]. */
    fun room(dayID: String): Int = (LIMIT - of(dayID).size).coerceAtLeast(0)

    /** Legt ein fertiges JPEG ab. [write] schreibt es in die übergebene Datei. false = voll, den Tag gibt es nicht mehr oder Schreiben ging schief. */
    @Synchronized
    fun add(dayID: String, time: Time, write: (File) -> Unit): Boolean {
        val dir = dir(dayID)
        if (dir.parentFile?.isDirectory != true || room(dayID) == 0) return false
        dir.mkdirs()
        val millis = Math.round(time * 1000)
        val target = generateSequence(1) { it + 1 }.map { File(dir, "$millis-$it.jpg") }.first { !it.exists() }
        val tmp = File(dir, target.name + ".tmp")
        val done = runCatching { write(tmp); tmp.length() > 0 && tmp.renameTo(target) }.getOrDefault(false)
        if (!done) { tmp.delete(); return false }
        _revision.value += 1
        return true
    }

    fun delete(photo: Photo) {
        photo.file.delete()
        _revision.value += 1
    }

    companion object {
        /** Höchstens so viele je Tag: bei rund 0,5 MB je Foto 15 MB. */
        const val LIMIT = 30

        /** Wo das Foto entstanden ist: Piste oder Lift zur Aufnahmezeit, null außerhalb der Fahrten. */
        fun place(time: Time, segments: List<Segment>, points: List<TrackPoint>, resort: Resort?): String? {
            val segment = segments.firstOrNull { time >= it.start && time <= it.end } ?: return null
            val index = points.binarySearchBy(time) { it.timestamp }.let { if (it < 0) -it - 2 else it }
            val key = segment.matches?.firstOrNull { it.key != null && index in it.startIndex..it.endIndex }?.key ?: segment.primaryKey ?: return null
            return resort?.titleForGroup(key)
        }
    }
}
