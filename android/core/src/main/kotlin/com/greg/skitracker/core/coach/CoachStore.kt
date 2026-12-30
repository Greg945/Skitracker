package com.greg.skitracker.core.coach

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.io.InputStream

/** Clip geht von selbst an die Person, die gefilmt wurde. */
@Serializable
data class ClipDelivery(
    /** Verbindung zu diesem Freund. */
    val crewID: String,
    /** Mitglied, das den Clip bekommt. */
    val to: String,
    val name: String,
    val sent: Boolean = false,
    /** Warum es endgültig nicht geht; null = unterwegs oder gesendet. */
    val problem: String? = null,
) {
    val isWaiting: Boolean get() = !sent && problem == null
}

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
    /** Beginn der Aufnahme laut Videodatei, Sekunden seit 1970 (nur normales Video). */
    val recordedAt: Double? = null,
    /** Normales Video: Messwerte dazunehmen. Muss man selbst einschalten. */
    val usesTracking: Boolean = false,
    /** An wen der Clip von selbst geschickt wird; null = niemand gewählt. */
    val delivery: ClipDelivery? = null,
) {
    val id: String get() = header.id
    /** Zu diesem Clip wird eine Abfahrt gesucht. */
    val wantsRide: Boolean get() = !plainVideo || (usesTracking && recordedAt != null)

    /** Beginn des Videos auf der Uhr dieses Handys. */
    fun startHere(clock: ClockOffset?): Double =
        (if (plainVideo) recordedAt ?: header.start else if (header.uncertainty != null && clock != null) header.start - clock.offset else header.start) - shift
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
    /** Verkleinerte Fassung, solange der Clip unterwegs ist. */
    fun outgoing(id: String) = File(File(directory, id), OUTGOING)

    /** Selbst gefilmt: verschiebt [recording] in den Speicher. */
    @Synchronized fun add(header: ClipHeader, recording: File, plainVideo: Boolean = false, recordedAt: Double? = null, delivery: ClipDelivery? = null): CoachEntry {
        val target = video(header.id)
        target.parentFile?.mkdirs()
        if (!recording.renameTo(target)) { recording.copyTo(target, overwrite = true); recording.delete() }
        return CoachEntry(header, plainVideo = plainVideo, recordedAt = recordedAt, delivery = delivery).also { save(it) }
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

    /** Von einem Freund angekommen: verschiebt [video] in den Speicher. */
    @Synchronized fun accept(header: ClipHeader, video: File): CoachEntry {
        entry(header.id)?.let { video.delete(); return it }
        val target = video(header.id)
        target.parentFile?.mkdirs()
        if (!video.renameTo(target)) { video.copyTo(target, overwrite = true); video.delete() }
        return CoachEntry(header, received = true).also { save(it) }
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
        const val OUTGOING = "outgoing.mp4"
        const val META = "clip.json"
    }
}
