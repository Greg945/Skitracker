package com.greg.skitracker.core.coach

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.io.InputStream

/** Ein Clip auf diesem Handy, mit allem, was dazu gespeichert ist. */
@Serializable
data class CoachEntry(
    val header: ClipHeader,
    /** Von jemand anderem gefilmt und hier geöffnet. */
    val received: Boolean = false,
    /** Feineinstellung von Hand, s: positiv = Messwerte später. */
    val shift: Double = 0.0,
    val context: CoachContext? = null,
    val data: RideData? = null,
    val report: CoachReport? = null,
    val analyzedAt: Double? = null,
    /** „Stimmt das?“ je Punkt (Titel). */
    val feedback: Map<String, Boolean> = emptyMap(),
    /** Normales Video aus der Galerie: keine Startzeit, also keine Messwerte. */
    val plainVideo: Boolean = false,
) {
    val id: String get() = header.id

    /** Beginn des Videos auf der Uhr dieses Handys. */
    fun startHere(clock: ClockOffset?): Double =
        (if (header.uncertainty != null && clock != null) header.start - clock.offset else header.start) - shift
}

/** Clips und Auswertungen, je Clip ein Ordner mit `clip.json` und `video.mp4`. */
class CoachStore(val directory: File) {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }
    private val _entries = MutableStateFlow<List<CoachEntry>>(emptyList())
    val entries: StateFlow<List<CoachEntry>> = _entries.asStateFlow()

    @Synchronized fun load() {
        _entries.value = directory.listFiles().orEmpty().filter { !it.name.startsWith("new-") && File(it, VIDEO).exists() }
            .mapNotNull { runCatching { json.decodeFromString(CoachEntry.serializer(), File(it, META).readText()) }.getOrNull() }
            .sortedByDescending { it.header.start }
    }

    fun entry(id: String): CoachEntry? = _entries.value.firstOrNull { it.id == id }
    fun video(id: String) = File(File(directory, id), VIDEO)

    /** Selbst gefilmt: verschiebt [recording] in den Speicher. */
    @Synchronized fun add(header: ClipHeader, recording: File, plainVideo: Boolean = false): CoachEntry {
        val target = video(header.id)
        target.parentFile?.mkdirs()
        if (!recording.renameTo(target)) { recording.copyTo(target, overwrite = true); recording.delete() }
        return CoachEntry(header, plainVideo = plainVideo).also { save(it) }
    }

    /** Clip von jemand anderem öffnen. Ein zweites Mal geöffnet, bleibt die Auswertung erhalten. */
    @Synchronized fun receive(input: InputStream): CoachEntry {
        directory.mkdirs()
        val temporary = File(directory, "new-${System.nanoTime()}")
        try {
            val header = ClipFile.read(input, temporary)
            entry(header.id)?.let { return it }
            val target = video(header.id)
            target.parentFile?.mkdirs()
            if (!temporary.renameTo(target)) temporary.copyTo(target, overwrite = true)
            return CoachEntry(header, received = true).also { save(it) }
        } finally {
            temporary.delete()
        }
    }

    @Synchronized fun save(entry: CoachEntry) {
        val dir = File(directory, entry.id).apply { mkdirs() }
        val temporary = File(dir, "$META.tmp")
        temporary.writeText(json.encodeToString(CoachEntry.serializer(), entry))
        if (!temporary.renameTo(File(dir, META))) { temporary.copyTo(File(dir, META), overwrite = true); temporary.delete() }
        _entries.value = (_entries.value.filter { it.id != entry.id } + entry).sortedByDescending { it.header.start }
    }

    @Synchronized fun update(id: String, change: (CoachEntry) -> CoachEntry) { entry(id)?.let { save(change(it)) } }

    @Synchronized fun delete(id: String) {
        entry(id) ?: return
        File(directory, id).deleteRecursively()
        _entries.value = _entries.value.filter { it.id != id }
    }

    companion object {
        const val VIDEO = "video.mp4"
        const val META = "clip.json"
    }
}
