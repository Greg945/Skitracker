package com.greg.skitracker.core.coach

import com.greg.skitracker.core.crew.CrewMembership
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import java.io.File
import java.io.IOException

/** Schickt gefilmte Clips von selbst an die gewählten Freunde und holt ab, was andere geschickt haben. */
class ClipExchange(
    private val store: CoachStore,
    private val post: ClipPost,
    /** Verbindungen zu allen Freunden. */
    private val memberships: () -> List<CrewMembership>,
    /** Verkleinert ein Video fürs Verschicken (Quelle, Ziel). */
    private val shrink: suspend (File, File) -> Unit,
    /** Neuer Clip und das Mitglied, das ihn geschickt hat. */
    private val onReceived: suspend (CoachEntry, String) -> Unit,
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    data class State(
        /** Anteil je Clip, der gerade hochgeladen wird. */
        val sending: Map<String, Double> = emptyMap(),
        /** Anteil des Clips, der gerade ankommt. */
        val receiving: Double? = null,
        /** Warum wartende Clips gerade nicht weggehen. */
        val waitingFor: ClipPost.Problem? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private val lock = Mutex()
    @Volatile private var again = false
    private var failures = 0
    /** Ein Clip ist nur zum Teil angekommen. */
    @Volatile private var interrupted = false
    private var retryAt = Double.NEGATIVE_INFINITY
    private var lastInbox = Double.NEGATIVE_INFINITY

    val hasOutgoing: Boolean get() = store.entries.value.any { it.delivery?.isWaiting == true }
    /** So lange warten, bis ein neuer Versuch lohnt, s; null = nichts offen oder schon dabei. */
    val retryIn: Double? get() = if (!lock.isLocked && (hasOutgoing || interrupted)) maxOf(1.0, retryAt - now()) else null

    /**
     * Ein Durchgang, nie zwei gleichzeitig. [force]: jemand schaut gerade hin, also nicht auf die Wartezeit nach einem Fehler achten.
     * [inbox]: auch nachsehen, ob etwas angekommen ist.
     */
    suspend fun run(force: Boolean = false, inbox: Boolean = true) {
        if (!lock.tryLock()) { again = true; return }
        try {
            var forced = force
            do {
                again = false
                val all = memberships()
                if (all.isEmpty()) { giveUpWithoutFriends(); return }
                if (!forced && now() < retryAt) return
                try {
                    sendAll(all)
                    if (inbox && (forced || now() - lastInbox >= INBOX_EVERY)) receiveAll(all)
                    failures = 0
                    retryAt = Double.NEGATIVE_INFINITY
                    _state.update { it.copy(waitingFor = null) }
                } catch (e: ClipPost.Failure) {
                    // Eine beendete Freundschaft merkt der normale Abgleich
                    retryAt = now() + minOf(MAX_WAIT, FIRST_WAIT * (1 shl minOf(failures++, 5)))
                    _state.update { it.copy(waitingFor = e.problem) }
                    return
                }
                forced = false
            } while (again)
        } finally {
            _state.update { it.copy(sending = emptyMap(), receiving = null) }
            lock.unlock()
        }
    }

    private fun giveUpWithoutFriends() {
        for (e in store.entries.value) e.delivery?.takeIf { it.isWaiting }?.let { fail(e.id, notFriends(it)) }
        failures = 0
        interrupted = false
    }

    private fun notFriends(d: ClipDelivery) = "Du bist mit ${d.name} nicht mehr befreundet."

    private fun fail(id: String, text: String) {
        store.outgoing(id).delete()
        store.update(id) { it.copy(delivery = it.delivery?.copy(problem = text)) }
    }

    private class Withdrawn : CancellationException("withdrawn")

    private suspend fun sendAll(all: List<CrewMembership>) {
        for (waiting in store.entries.value.filter { it.delivery?.isWaiting == true }.sortedBy { it.header.start }) {
            val id = waiting.id
            val d = store.entry(id)?.delivery?.takeIf { it.isWaiting } ?: continue
            val m = all.firstOrNull { it.crewID == d.crewID }
            if (m == null) { fail(id, notFriends(d)); continue }
            _state.update { it.copy(sending = mapOf(id to 0.0)) }
            try {
                val file = outgoing(id)
                post.send(m, waiting.header, d.to, file) { part ->
                    if (store.entry(id)?.delivery != d) throw Withdrawn()   // gelöscht oder jemand anderen gewählt
                    _state.update { it.copy(sending = mapOf(id to part)) }
                }
                store.outgoing(id).delete()
                store.update(id) { if (it.delivery == d) it.copy(delivery = d.copy(sent = true)) else it }
            } catch (_: Withdrawn) {
                ClipPost.clipID(id)?.let { post.discard(m, it) }
            } catch (e: ClipPost.Failure) {
                when (e.problem) {
                    ClipPost.Problem.NO_RECIPIENT, ClipPost.Problem.NOT_MEMBER -> fail(id, notFriends(d))
                    ClipPost.Problem.TOO_BIG -> fail(id, "Der Clip ist zu groß.")
                    ClipPost.Problem.BROKEN -> fail(id, "Der Clip lässt sich nicht lesen.")
                    // Vom Server verschwunden (7 Tage um): beim nächsten Versuch neu ankündigen
                    else -> throw e
                }
            } catch (e: IOException) {
                if (store.entry(id) != null) fail(id, "Der Clip lässt sich nicht lesen.")
            } finally {
                _state.update { it.copy(sending = emptyMap()) }
            }
        }
    }

    /** Verkleinerte Fassung. Bleibt bis zum Ende liegen: Nach einer Unterbrechung müssen die Stücke zusammenpassen. */
    private suspend fun outgoing(id: String): File {
        val target = store.outgoing(id)
        if (target.exists()) return target
        val temporary = File(target.path + ".tmp")
        try {
            shrink(store.video(id), temporary)
        } catch (e: CancellationException) {
            temporary.delete()
            throw e
        } catch (_: Exception) {
            store.video(id).copyTo(temporary, overwrite = true)   // dann eben in voller Größe
        }
        if (!temporary.renameTo(target)) throw IOException("rename")
        return target
    }

    private suspend fun receiveAll(all: List<CrewMembership>) {
        val clips = all.flatMap { m ->
            try {
                post.inbox(m).map { m to it }
            } catch (e: ClipPost.Failure) {
                // Dieser Freund ist weg, die Clips der anderen kommen trotzdem
                if (e.problem == ClipPost.Problem.NOT_MEMBER) emptyList() else throw e
            }
        }
        lastInbox = now()
        interrupted = false
        val files = clips.map { (m, clip) -> Triple(m, clip, File(store.directory, "$PREFIX${clip.id}")) }
        store.directory.listFiles().orEmpty().filter { it.name.startsWith(PREFIX) && files.none { f -> f.third == it } }.forEach { it.delete() }
        for ((m, clip, file) in files) {
            if (store.entry(clip.header.id) == null) {
                store.directory.mkdirs()
                try {
                    _state.update { it.copy(receiving = 0.0) }
                    post.fetch(m, clip, file) { part -> _state.update { it.copy(receiving = part) } }
                    onReceived(store.accept(clip.header, file), clip.from)
                } catch (e: ClipPost.Failure) {
                    when (e.problem) {
                        ClipPost.Problem.GONE -> { file.delete(); continue }
                        ClipPost.Problem.BROKEN -> file.delete()   // wegräumen, sonst käme er immer wieder
                        else -> { interrupted = true; throw e }
                    }
                } finally {
                    _state.update { it.copy(receiving = null) }
                }
            }
            post.discard(m, clip.id)
        }
    }

    companion object {
        private const val PREFIX = "inbox-"
        private const val FIRST_WAIT = 30.0
        private const val MAX_WAIT = 600.0
        private const val INBOX_EVERY = 20.0
    }
}
