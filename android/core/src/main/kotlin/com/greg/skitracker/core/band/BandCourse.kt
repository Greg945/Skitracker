package com.greg.skitracker.core.band

import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.core.learn.SnowboardCourse
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable

/**
 * Snowboard-Kurs auf dem Huawei Band: hält die Animation der gewählten Übung als Zifferblatt bereit und lädt die nächste vor.
 * Spricht mit „Gadgetbridge IMU“ immer nur in einem Auftrag und wartet auf dessen Ergebnis. Ohne Android, damit sich der Ablauf
 * mit einem nachgebauten Band testen lässt.
 */
class BandCourse(
    saved: Saved,
    private val save: (Saved) -> Unit,
    /** Ein Broadcast an Gadgetbridge IMU. */
    private val send: (Map<String, Any>) -> Unit,
    /** Legt die Datei bereit und gibt Gadgetbridge IMU das Leserecht; liefert die URI. */
    private val share: suspend (file: String) -> String?,
    /** Nimmt das Leserecht zurück. */
    private val unshare: (uri: String) -> Unit,
    private val log: (String) -> Unit = {},
) {
    /** Übersteht einen Neustart der App. */
    @Serializable
    data class Saved(
        val drill: String? = null,
        val part: Int = 0,
        /** Selbst installiert: ID am Band → Datei. Nur diese löscht die App ohne Rückfrage. */
        val own: Map<String, String> = emptyMap(),
        /** Laufende oder unklar geendete Übertragung, mit den IDs davor. */
        val pending: Pending? = null,
        /** Zifferblatt der normalen Anzeige. */
        val home: String? = null,
    )

    @Serializable data class Pending(val file: String, val before: Set<String>)

    enum class Phase { OFF, CHECKING, LOADING, PRELOADING, READY, PROBLEM }

    data class State(
        val phase: Phase = Phase.OFF, val drill: Drill, val part: Int = 0, /** Übertragung in Prozent. */ val progress: Int? = null, val problem: String? = null,
        /** Fremde Zifferblätter, die einer Animation den Platz nehmen. Löschen nur nach Rückfrage. */
        val inTheWay: List<BandFace> = emptyList(),
    ) {
        val parts get() = CourseFaces.of(drill)
        val number get() = SnowboardCourse.drills.indexOf(drill) + 1
    }

    private data class Target(val on: Boolean, val drill: Drill, val part: Int, val goofy: Boolean = false, val attempt: Int = 0, val approved: Set<String> = emptySet())
    private data class Event(val name: String, val value: String?)
    private sealed interface Reply { data class Ok(val value: String?) : Reply; data class Failed(val reason: String) : Reply }

    private var saved = saved
    private val target: MutableStateFlow<Target>
    private val _state: MutableStateFlow<State>
    private val events = Channel<Event>(Channel.UNLIMITED)

    init {
        val drill = saved.drill?.let { SnowboardCourse.drill(it) } ?: SnowboardCourse.drills.first()
        val part = saved.part.coerceIn(CourseFaces.of(drill).indices)
        target = MutableStateFlow(Target(false, drill, part))
        _state = MutableStateFlow(State(drill = drill, part = part))
    }

    val state: StateFlow<State> = _state.asStateFlow()

    /** Hat der Nutzer schon einmal eine Übung fürs Band gewählt? */
    val hasSelection: Boolean get() = saved.drill != null

    val isOn: Boolean get() = target.value.on

    /** Eine Datei ist unterwegs: Jetzt nichts anderes ans Band schicken. */
    @Volatile var transferring = false
        private set

    fun turn(on: Boolean) = target.update { it.copy(on = on) }

    /** Rechter Fuß vorne: Das Band bekommt die gespiegelten Animationen. */
    fun setGoofy(goofy: Boolean) = target.update { it.copy(goofy = goofy) }

    fun select(drill: Drill, part: Int = 0) {
        val p = part.coerceIn(CourseFaces.of(drill).indices)
        target.update { it.copy(drill = drill, part = p) }
        _state.update { it.copy(drill = drill, part = p) }
        store { it.copy(drill = drill.id, part = p) }
    }

    fun input(input: CourseInput) {
        val s = state.value
        val at = SnowboardCourse.drills.indexOf(s.drill)
        when (input) {
            CourseInput.NEXT -> SnowboardCourse.drills.getOrNull(at + 1)?.let { select(it) }
            CourseInput.PREVIOUS -> SnowboardCourse.drills.getOrNull(at - 1)?.let { select(it) }
            CourseInput.PART -> if (s.parts.size > 1) select(s.drill, (s.part + 1) % s.parts.size)
        }
    }

    fun retry() = target.update { it.copy(attempt = it.attempt + 1) }

    /** Der Nutzer hat bestätigt, dass genau dieses fremde Zifferblatt gelöscht werden darf. */
    fun approveDeletion(id: String) = target.update { it.copy(attempt = it.attempt + 1, approved = it.approved + id) }

    /** `BAND_EVENT` von Gadgetbridge IMU. */
    fun onEvent(name: String, value: String?) { if (name.startsWith("watchface_")) events.trySend(Event(name, value)) }

    /** Seite „Übung“ der Musik-Ansicht, null wenn der Kurs aus ist. */
    fun page(): CoursePage? {
        if (!isOn) return null
        val s = state.value
        val count = SnowboardCourse.drills.size
        val second = when (s.phase) {
            Phase.PROBLEM -> "Animation fehlt, siehe App"
            Phase.CHECKING, Phase.LOADING, Phase.OFF -> "Animation wird geladen"
            Phase.PRELOADING, Phase.READY -> if (s.parts.size > 1) "Teil ${s.part + 1} von 2: ${s.parts[s.part].title}" else "Lauter: weiter, Leiser: zurück"
        }
        return CoursePage("${s.number}/$count ${s.drill.title}", second, 10 + 80 * (s.number - 1) / (count - 1))
    }

    /** Läuft, bis der Kurs ausgeschaltet ist und das Band wieder die normale Anzeige zeigt. */
    suspend fun run() {
        var capacity = FacePlanner.CAPACITY
        var current: Target? = null
        var failures = 0
        var steps = 0
        var installs = 0
        var retryAfter: Long? = 0L   // null: erst weitermachen, wenn der Nutzer etwas ändert
        try {
            while (true) {
                val wait = retryAfter
                val last = current
                if (wait == null) target.first { it != last } else if (wait > 0) withTimeoutOrNull(wait) { target.first { it != last } }
                var t = target.value
                if (t != last) {
                    // Wer schnell weiterblättert, soll nicht jede Übung unterwegs laden
                    while (last != null && t.on) {
                        delay(SETTLE)
                        if (target.value == t) break
                        t = target.value
                    }
                    current = t; failures = 0; steps = 0; installs = 0
                }
                retryAfter = 0
                if (_state.value.phase in listOf(Phase.OFF, Phase.READY, Phase.PROBLEM)) phase(if (t.on) Phase.CHECKING else Phase.OFF)

                fun failed(reason: String) {
                    log("Band-Kurs: $reason")
                    failures++
                    val final = reason in FINAL || steps >= MAX_STEPS || installs >= MAX_INSTALLS
                    if (final || failures >= BACKOFF.size) _state.update { it.copy(phase = Phase.PROBLEM, progress = null, problem = explain(reason)) }
                    retryAfter = if (final) null else BACKOFF.getOrElse(failures - 1) { SLOW_RETRY }
                }

                val answer = command("list")
                val faces = (answer as? Reply.Ok)?.let { BandFace.parse(it.value) }
                if (faces == null) {
                    if (!t.on && failures >= 1) return   // Band nicht da: nicht ewig auf das Zurückschalten warten
                    failed((answer as? Reply.Failed)?.reason ?: "bad_list")
                    continue
                }
                remember(faces)
                val own = saved.own
                val home = FacePlanner.home(faces, own.keys, saved.home)
                if (home != null && home.id != saved.home) store { it.copy(home = home.id) }
                val inTheWay = if (FacePlanner.slots(faces, own.keys, capacity) >= 2) emptyList() else faces.filter { it.id !in own && !it.factory && it.id != home?.id }
                _state.update { it.copy(inTheWay = inTheWay) }

                if (!t.on) {
                    val showing = faces.firstOrNull { it.active && it.id in own }
                    if (showing == null || home == null || failures >= 2) return
                    if (command("activate", "id" to home.id) is Reply.Failed) { failures++; retryAfter = BACKOFF[0] }
                    continue
                }

                val show = CourseFaces.of(t.drill)[t.part].file(t.goofy)
                val step = FacePlanner.next(faces, own, show, CourseFaces.wanted(t.drill, t.goofy), home, capacity, t.approved)
                steps++
                val reply = when (step) {
                    FacePlanner.Step.Done -> {
                        _state.update { it.copy(phase = Phase.READY, progress = null, problem = null) }
                        retryAfter = null
                        continue
                    }
                    FacePlanner.Step.NoSpace -> { failed("full"); continue }
                    is FacePlanner.Step.Activate -> command("activate", "id" to step.id)
                    is FacePlanner.Step.Delete -> command("delete", "id" to step.id).also { r ->
                        if (r is Reply.Ok) store { it.copy(own = it.own - step.id) }
                    }
                    is FacePlanner.Step.Install -> {
                        if (steps >= MAX_STEPS || installs >= MAX_INSTALLS) { failed("rejected"); continue }
                        installs++
                        install(step.file, faces, preload = step.file != show)
                    }
                }
                if (reply is Reply.Failed) {
                    if (reply.reason == "too_many" || reply.reason == "no_space") {
                        // Passt weniger drauf als gedacht: mit der echten Grenze neu planen
                        log("Band-Kurs: nur Platz für ${faces.size} Zifferblätter")
                        capacity = minOf(capacity - 1, faces.size)
                    } else failed(reply.reason)
                } else {
                    failures = 0
                    if (steps >= MAX_STEPS) failed("rejected")
                }
            }
        } finally {
            transferring = false
            _state.update { it.copy(phase = Phase.OFF, progress = null, problem = null, inTheWay = emptyList()) }
        }
    }

    private suspend fun install(file: String, faces: List<BandFace>, preload: Boolean): Reply {
        phase(if (preload) Phase.PRELOADING else Phase.LOADING)
        delay(ANNOUNCE)   // die Musik-Ansicht zeigt noch schnell den neuen Text, während der Übertragung geht das nicht
        val uri = share(file) ?: return Reply.Failed("not_readable")
        val before = faces.map { it.id }.toSet()
        store { it.copy(pending = Pending(file, before)) }
        transferring = true
        try {
            val reply = command("install", "uri" to uri, timeout = INSTALL_TIMEOUT)
            if (reply is Reply.Ok) store { s ->
                // Nur eine wirklich neue ID gilt als unsere, sonst könnte später ein fremdes Zifferblatt gelöscht werden
                if (reply.value.isNullOrEmpty() || reply.value in before) s else s.copy(own = s.own + (reply.value to file), pending = null)
            }
            return reply
        } finally {
            transferring = false
            unshare(uri)
            _state.update { it.copy(progress = null) }
        }
    }

    /** Gleicht die gemerkten IDs mit dem Band ab. */
    private fun remember(faces: List<BandFace>) {
        val names = faces.associate { it.id to it.name }
        // Verspätete Meldungen können zur falschen Datei gezählt worden sein: Der Name am Band entscheidet
        var own = saved.own.filterKeys { it in names }.mapValues { (id, file) -> names[id]?.takeIf { it in CourseFaces.files } ?: file }
        val pending = saved.pending
        // Übertragung ohne Rückmeldung (Zeit abgelaufen, App beendet): Das neue Zifferblatt mit genau diesem Namen ist unseres
        val late = pending?.let { p -> faces.firstOrNull { it.id !in p.before && it.id !in own && it.name == p.file && !it.factory } }
        if (late != null) own = own + (late.id to late.name)
        store { it.copy(own = own, pending = if (late != null) null else pending) }
    }

    private suspend fun command(name: String, vararg extras: Pair<String, String>, timeout: Long = TIMEOUT): Reply {
        while (events.tryReceive().isSuccess) Unit   // Antworten auf frühere Aufträge
        send(mapOf("watchface" to name) + extras)
        val expected = when (name) { "list" -> "watchface_list"; "install" -> "watchface_installed"; "activate" -> "watchface_activated"; else -> "watchface_deleted" }
        val id = extras.firstOrNull { it.first == "id" }?.second
        while (true) {
            val e = withTimeoutOrNull(timeout) { events.receive() } ?: return Reply.Failed("no_answer")
            when {
                e.name == "watchface_progress" -> if (name == "install") _state.update { it.copy(progress = e.value?.toIntOrNull()?.coerceIn(0, 100)) }
                e.name == "watchface_error" -> return Reply.Failed(e.value ?: "unknown")
                e.name == expected && (id == null || e.value == null || e.value == id) -> return Reply.Ok(e.value)
            }
        }
    }

    private fun phase(phase: Phase) = _state.update { it.copy(phase = phase, progress = null, problem = null) }

    @Synchronized
    private fun store(change: (Saved) -> Saved) {
        val new = change(saved)
        if (new != saved) { saved = new; save(new) }
    }

    companion object {
        const val SETTLE = 1_500L
        const val ANNOUNCE = 1_500L
        /** Wartegrenzen aus der Anbindungs-Doku, ms; beim Installieren ohne neuen Fortschritt. */
        const val TIMEOUT = 30_000L
        const val INSTALL_TIMEOUT = 90_000L
        private val BACKOFF = listOf(5_000L, 15_000L, 30_000L)
        const val SLOW_RETRY = 120_000L
        /** Grenzen je gewählter Übung, damit ein unerwartetes Band keine Endlosschleife auslöst. */
        private const val MAX_STEPS = 25
        private const val MAX_INSTALLS = 5
        /** Wiederholen hilft nicht. */
        private val FINAL = setOf("full", "rejected", "not_readable", "no_watchface", "wrong_size", "too_big", "no_uri", "no_id", "unknown_command")

        fun explain(reason: String): String = when (reason) {
            "full" -> "Auf dem Band ist kein Platz für eine Animation."
            "rejected", "not_confirmed" -> "Das Band übernimmt die Animation nicht."
            "no_answer" -> "Gadgetbridge IMU antwortet nicht. Ist das Band dort verbunden und die App aktuell (ab 31.12.2026)?"
            "timeout", "disconnected", "not_sent" -> "Das Band ist gerade nicht erreichbar."
            "busy" -> "Das Band ist mit einer anderen Übertragung beschäftigt."
            "not_readable" -> "Gadgetbridge IMU kann die Datei der Animation nicht lesen."
            "wrong_size" -> "Die Animation passt nicht zum Display dieses Bands."
            else -> "Das hat nicht geklappt ($reason)."
        }
    }
}
