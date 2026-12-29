package com.greg.skitracker.core.crew

import kotlinx.coroutines.CoroutineDispatcher
import com.greg.skitracker.core.domain.GeoPoint
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.coroutines.cancellation.CancellationException

/**
 * Live-Positionen deiner Crew (wie `CrewLiveService.swift`): gründen, einladen, beitreten, eigene Position senden und die
 * der anderen holen. Gesendet wird nur, während ein Skitag läuft oder eine Ansicht mit Freunden offen ist ([tick]).
 *
 * Alles läuft nacheinander auf [thread]; deshalb keine Sperre, die sich mit der der `TrackingSession` verhaken könnte.
 */
class CrewLive(
    private val file: File?,
    private val scope: CoroutineScope,
    private val transport: CrewTransport = HttpCrewTransport(),
    private val policy: CrewSyncPolicy = CrewSyncPolicy(),
    private val thread: CoroutineDispatcher = Dispatchers.Default.limitedParallelism(1),
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    enum class Problem(val text: String) {
        OFFLINE("Kein Netz. Versuch es gleich noch einmal."),
        INVITE_EXPIRED("Die Einladung ist abgelaufen oder wurde schon benutzt. Lass dir eine neue schicken."),
        CREW_FULL("Diese Crew ist voll."),
        NOT_MEMBER("Du bist nicht mehr in dieser Crew."),
        SERVER("Der Crew-Server antwortet gerade nicht richtig. Versuch es später noch einmal."),
    }

    class Failure(val problem: Problem) : IOException(problem.text)

    data class State(
        val membership: CrewMembership? = null,
        /** Alle Mitglieder, auch du selbst, in der Reihenfolge des Beitritts. */
        val members: List<CrewMember> = emptyList(),
        /** Unsichtbar: eigene Position wird nicht gesendet und auf dem Server gelöscht. */
        val isHidden: Boolean = false,
        /** Die letzten Versuche sind gescheitert (Funkloch). */
        val isOffline: Boolean = false,
        /** Hinweis, der stehen bleibt (z. B. aus der Crew entfernt). */
        val notice: String? = null,
        /** Aus einem Link geöffnete Einladung; die Ansicht fragt nach, bevor etwas geteilt wird. */
        val pendingInvite: CrewInvite? = null,
        /** Uhr für „vor 3 min“, läuft mit jedem Versuch weiter. */
        val clock: Double = 0.0,
        /** Von dir gesetzter (oder aufgehobener) Treffpunkt. */
        val myMeet: CrewMeetingPoint? = null,
        /** Pisten-Bewertungen der Freunde, je Mitglied. */
        val friendRatings: Map<String, RatingBook> = emptyMap(),
    ) {
        /** Der gültige Treffpunkt der Crew, egal wer ihn gesetzt hat. */
        val meetingPoint: CrewMeetingPoint?
            get() = if (!isMember) null else CrewMeetingPoint.current(friends.mapNotNull { it.meet } + listOfNotNull(myMeet), clock)

        /** Wer den gültigen Treffpunkt gesetzt hat; null = du. */
        val meetingHost: CrewMember?
            get() {
                val m = meetingPoint ?: return null
                if (m == myMeet) return null
                return friends.firstOrNull { it.meet == m }
            }

        val isMember: Boolean get() = membership != null
        val friends: List<CrewMember> get() = members.filter { it.id != membership?.memberID }
        val isOwner: Boolean get() = members.firstOrNull { it.id == membership?.memberID }?.isOwner ?: false
    }

    @Serializable
    private data class Stored(
        val membership: CrewMembership? = null, val members: List<CrewMember> = emptyList(), val isHidden: Boolean = false,
        val myMeet: CrewMeetingPoint? = null,
    )

    @Serializable
    private data class SyncReply(
        val watched: Boolean, val members: List<Member>,
        /** So viele Clips warten auf dieses Handy; fehlt beim alten Server. */
        val clips: Int = 0,
    ) {
        @Serializable
        data class Member(
            val id: String, val owner: Boolean, val profile: String, val position: String? = null, val age: Double? = null,
            /** Stand der Bewertungen; fehlt bei keinen. */
            val ratings: Long? = null,
        )
    }

    @Serializable
    private data class RatingsReply(val members: List<Member>) {
        @Serializable
        data class Member(val id: String, val ratings: String, val version: Long)
    }

    @Serializable
    private data class RatingState(
        /** Zu dieser Crew gehört der Stand. */
        val crewID: String? = null,
        /** Stand je Mitglied beim letzten Abruf (auch der eigene). */
        val versions: Map<String, Long> = emptyMap(),
        val friends: Map<String, RatingBook> = emptyMap(),
        /** Was zuletzt hochgeladen wurde. */
        val sent: RatingBook? = null,
    )

    @Serializable private data class InviteReply(val code: String)
    @Serializable private data class ErrorReply(val error: String)

    /** Bewertungen in eigener Datei: Sie ändern sich selten, der Rest mit jeder Position. */
    private val ratingsFile = file?.let { File(it.parentFile, "crew-ratings.json") }
    private var ratingState = RatingState()

    private val _state = MutableStateFlow(load())
    val state: StateFlow<State> = _state.asStateFlow()

    // Von der App gesetzt
    @Volatile var isRecording: () -> Boolean = { false }
    @Volatile var profile: () -> CrewProfile = { CrewProfile("?") }
    /** Aktuelle Position oder null, wenn es keine frische gibt. Nie aus einem Replay. */
    @Volatile var currentPosition: () -> CrewPosition? = { null }
    /** Eigene Bewertungen für die Crew; null = keine oder nicht geteilt. */
    @Volatile var ownRatings: () -> RatingBook? = { null }

    /** Einladung ist auf dem Bildschirm. */
    @Volatile var isInviting = false
        set(value) { field = value; if (value) tick() }

    /** Eine Ansicht mit Freunden ist offen und die App sichtbar. */
    @Volatile var isWatching = false
        set(value) {
            if (field == value) return
            field = value
            _state.update { it.copy(clock = now()) }
            synchronized(this) {
                ticker?.cancel()
                ticker = if (!value) null else scope.launch(thread) { while (isActive) { tickNow(); delay(2_000) } }
            }
        }

    private var ticker: Job? = null
    private var lastAttempt = Double.NEGATIVE_INFINITY
    private var failures = 0
    private var watched = false
    private var syncing = false
    private var syncAgain = false
    private var sentProfile: CrewProfile? = null
    private var syncingRatings = false
    private var lastRatingsSync = Double.NEGATIVE_INFINITY
    /** Nach einem Fehler erst dann wieder von selbst versuchen. */
    private var retryRatingsAt = Double.NEGATIVE_INFINITY
    private var ratingsUpload: Job? = null
    /** Beitritt, dessen Antwort verloren ging: Der nächste Versuch nimmt dieselbe Kennung. */
    private var joinAttempt: Pair<String, CrewMembership>? = null

    // Crew

    /** Neue Einladung; gründet beim ersten Mal die Crew. */
    suspend fun makeInvite(): CrewInvite = withContext(thread) {
        val m = _state.value.membership ?: CrewMembership.founding().also {
            request("PUT", "", it) { put("profile", CrewSeal(it).sealProfile(profile(), it.memberID)) }
            adopt(it)
        }
        val reply = decode(InviteReply.serializer(), request("POST", "/invites", m) {})
        CrewInvite(m.crewID, m.key, reply.code)
    }

    suspend fun join(invite: CrewInvite) = withContext(thread) {
        val old = _state.value.membership
        if (old?.crewID == invite.crewID) return@withContext
        val m = joinAttempt?.takeIf { it.first == invite.code }?.second ?: CrewMembership.joining(invite)
        joinAttempt = invite.code to m
        request("POST", "/join", m) {
            put("code", invite.code)
            put("profile", CrewSeal(m).sealProfile(profile(), m.memberID))
        }
        joinAttempt = null
        adopt(m)
        // Erst wenn der Beitritt geklappt hat, die alte Crew verlassen
        if (old != null) try { request("DELETE", "/members/${old.memberID}", old, null) } catch (_: Failure) {}
        syncNow()
    }

    suspend fun leave() = withContext(thread) {
        val m = _state.value.membership ?: return@withContext
        try {
            request("DELETE", "/members/${m.memberID}", m, null)
        } catch (e: Failure) {
            if (e.problem != Problem.NOT_MEMBER) throw e
        }
        forget(m)
    }

    /** Nur für die Person, die die Crew gegründet hat. */
    suspend fun remove(member: CrewMember) = withContext(thread) {
        val m = _state.value.membership ?: return@withContext
        request("DELETE", "/members/${member.id}", m, null)
        _state.update { s -> s.copy(members = s.members.filter { it.id != member.id }, friendRatings = s.friendRatings - member.id) }
        ratingState = ratingState.copy(friends = ratingState.friends - member.id, versions = ratingState.versions - member.id)
        saveRatings()
        save()
    }

    fun setHidden(hidden: Boolean) {
        _state.update { it.copy(isHidden = hidden) }
        scope.launch(thread) { save(); syncNow() }
    }

    /** Name oder Farbe geändert. */
    /** Ein Freund antwortet nicht auf seinen Sturz-Hinweis (Freund, Zeitpunkt). */
    @Volatile var onFriendFall: ((CrewMember, Double) -> Unit)? = null
    /** Nach jedem gelungenen Abgleich, mit der Zahl der wartenden Clips. */
    @Volatile var onSynced: ((Int) -> Unit)? = null
    private val knownFalls = HashSet<String>()

    fun setMeetingPoint(point: GeoPoint, title: String, at: Double?) {
        _state.update { it.copy(myMeet = CrewMeetingPoint.set(nextMeetStamp(), point, title, at)) }
        save()
        scope.launch(thread) { syncNow() }
    }

    /** Hebt den Treffpunkt für alle auf (ein neuerer, leerer Eintrag). */
    fun clearMeetingPoint() {
        _state.update { it.copy(myMeet = CrewMeetingPoint.set(nextMeetStamp(), null, "")) }
        save()
        scope.launch(thread) { syncNow() }
    }

    /** Immer neuer als alle bekannten, auch wenn die Uhr eines Freundes vorgeht. */
    private fun nextMeetStamp(): Double = maxOf(now(), (_state.value.friends.mapNotNull { it.meet?.t }.maxOrNull() ?: 0.0) + 1)

    private fun reportFalls() {
        for (f in _state.value.friends) {
            val t = f.fallTime(now()) ?: continue
            if (knownFalls.add("${f.id}|$t")) onFriendFall?.invoke(f, t)
        }
    }

    fun profileChanged() { if (isWatching) scope.launch(thread) { syncNow() } }

    /** Link aus einer Nachricht, dem Browser oder von der Kamera. */
    fun open(text: String): Boolean {
        val invite = CrewInvite.parse(text) ?: return false
        _state.update {
            if (it.membership?.crewID == invite.crewID) it.copy(notice = "In dieser Crew bist du schon.")
            else it.copy(pendingInvite = invite)
        }
        return true
    }

    fun dismissInvite() = _state.update { it.copy(pendingInvite = null) }

    // Abgleich

    /** Alle paar Sekunden während der Aufzeichnung oder mit offener Karte: gleicht ab, wenn es Zeit ist. */
    fun tick() { if (_state.value.isMember) scope.launch(thread) { tickNow() } }

    private suspend fun tickNow() {
        if (!_state.value.isMember || syncing || !(isWatching || isInviting || isRecording())) return
        if (now() - lastAttempt >= policy.interval(isWatching, watched, isInviting, failures)) sync()
    }

    private suspend fun syncNow() {
        if (syncing) syncAgain = true else sync()
    }

    suspend fun sync(): Unit = withContext(thread) {
        val m = _state.value.membership
        if (syncing || m == null) return@withContext
        val seal = CrewSeal(m)
        syncing = true
        lastAttempt = now()
        try {
            val hidden = _state.value.isHidden
            val profile = profile().copy(meet = _state.value.myMeet)
            val position = if (hidden) null else currentPosition()
            val text = request("POST", "/sync", m) {
                put("watching", isWatching)
                if (hidden) put("position", JsonNull)
                else if (position != null) put("position", seal.sealPosition(position, m.memberID))
                if (profile != sentProfile) put("profile", seal.sealProfile(profile, m.memberID))
            }
            if (_state.value.membership != m) return@withContext   // inzwischen verlassen oder gewechselt
            val reply = decode(SyncReply.serializer(), text)
            sentProfile = profile
            watched = reply.watched
            failures = 0
            val old = _state.value.members
            val members = reply.members.map { member(it, seal, old) }
            _state.update { it.copy(members = members, isOffline = false) }
            if (members != old) save()
            reportFalls()
            onSynced?.invoke(reply.clips)
            // Bewertungen nur holen, wenn sich etwas geändert hat und jemand hinschaut; eigene gehen auch aus der Tasche weg.
            val versions = reply.members.mapNotNull { r -> r.ratings?.let { r.id to it } }.toMap()
            if (((isWatching && versions != ratingState.versions) || ownRatings() != ratingState.sent) && now() >= retryRatingsAt) {
                scope.launch(thread) { syncRatings() }
            }
        } catch (e: Failure) {
            if (e.problem == Problem.NOT_MEMBER) {
                if (_state.value.membership == m) {
                    forget(m)
                    _state.update { it.copy(notice = Problem.NOT_MEMBER.text) }
                }
            } else {
                failures++
                _state.update { it.copy(isOffline = failures >= 2) }
            }
        } finally {
            syncing = false
            _state.update { it.copy(clock = now()) }
            if (syncAgain) { syncAgain = false; scope.launch(thread) { syncNow() } }
        }
    }

    private fun member(r: SyncReply.Member, seal: CrewSeal, old: List<CrewMember>): CrewMember {
        val p = seal.openProfile(r.profile, r.id)
        val known = old.firstOrNull { it.id == r.id }
        val position = r.position?.let { seal.openPosition(it, r.id) }
        // Gleiche Position: Zeitpunkt behalten, sonst zittert er mit jeder Rundung
        val same = position != null && position == known?.position
        return CrewMember(
            r.id, p?.name ?: known?.name ?: "?", p?.color ?: known?.color ?: "#7A5CFF", r.owner, position,
            if (position == null) null else if (same) known.updated else r.age?.let { now() - it },
            if (p == null) known?.meet else p.meet,
            if (p == null) known?.stats else p.stats,
        )
    }

    // Bewertungen

    /** Eigene Bewertung geändert: gleich hochladen, aber mehrere Tipps hintereinander zusammen. */
    fun ratingsChanged() {
        if (!_state.value.isMember) return
        synchronized(this) {
            ratingsUpload?.cancel()
            ratingsUpload = scope.launch(thread) {
                delay(1_500)
                // Eigener Auftrag: Der nächste Tipp darf eine laufende Anfrage nicht abbrechen
                scope.launch(thread) { syncRatings() }
            }
        }
    }

    /** Eine Ansicht zeigt Bewertungen: höchstens jede Minute nachsehen. Schickt keine Position. */
    suspend fun refreshRatings() = withContext(thread) {
        if (now() - lastRatingsSync >= 60 && now() >= retryRatingsAt) syncRatings()
    }

    /** Schickt die eigenen Bewertungen, wenn sie sich geändert haben, und holt die der anderen. */
    suspend fun syncRatings(): Unit = withContext(thread) {
        val m = _state.value.membership
        if (syncingRatings || m == null) return@withContext
        val seal = CrewSeal(m)
        syncingRatings = true
        try {
            do {   // Während der Anfrage kann noch eine Bewertung dazugekommen sein
                val own = ownRatings()
                val text = request("POST", "/ratings", m) {
                    if (own != ratingState.sent) {
                        if (own == null) put("ratings", JsonNull) else put("ratings", seal.sealRatings(own, m.memberID))
                    }
                }
                if (_state.value.membership != m) return@withContext
                val reply = decode(RatingsReply.serializer(), text)
                val versions = reply.members.associate { it.id to it.version }
                val friends = reply.members.filter { it.id != m.memberID }
                    .mapNotNull { r -> seal.openRatings(r.ratings, r.id)?.let { r.id to it } }.toMap()
                // Kennt der Server die eigenen nicht (mehr), gehen sie beim nächsten Mal neu hin
                ratingState = RatingState(m.crewID, versions, friends, if (m.memberID in versions) own else null)
                _state.update { it.copy(friendRatings = friends) }
                saveRatings()
            } while (ownRatings() != own)
            lastRatingsSync = now()
            retryRatingsAt = Double.NEGATIVE_INFINITY
        } catch (_: Failure) {
            // Aus der Crew entfernt meldet der normale Abgleich; hier später noch einmal versuchen.
            retryRatingsAt = now() + 60
        } finally {
            syncingRatings = false
        }
    }

    /** Andere Crew oder keine mehr: Die Bewertungen der alten gehören nicht hierher. */
    private fun forgetRatings() {
        ratingState = RatingState(_state.value.membership?.crewID)
        _state.update { it.copy(friendRatings = emptyMap()) }
        lastRatingsSync = Double.NEGATIVE_INFINITY
        retryRatingsAt = Double.NEGATIVE_INFINITY
        saveRatings()
    }

    private fun saveRatings() { ratingsFile?.let { write(it, RatingState.serializer(), ratingState) } }

    // Intern

    /** [body] null = ohne Inhalt. */
    private suspend fun request(method: String, path: String, m: CrewMembership, body: (JsonObjectBuilder.() -> Unit)?): String {
        val reply = try {
            transport.send(method, "v1/crews/${m.crewID}$path", m.authorization, body?.let { json.encodeToString(JsonObject.serializer(), buildJsonObject(it)) })
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            throw Failure(Problem.OFFLINE)
        }
        if (reply.status in 200..299) return reply.body
        // Nur eindeutige Antworten des eigenen Servers zählen, nicht z. B. die Anmeldeseite eines Hotel-WLANs
        throw Failure(
            when (runCatching { json.decodeFromString(ErrorReply.serializer(), reply.body).error }.getOrNull()) {
                "not_a_member", "crew_not_found" -> Problem.NOT_MEMBER
                "invite_expired" -> Problem.INVITE_EXPIRED
                "crew_full" -> Problem.CREW_FULL
                else -> Problem.SERVER
            },
        )
    }

    private fun <T> decode(serializer: kotlinx.serialization.KSerializer<T>, text: String): T =
        try { json.decodeFromString(serializer, text) } catch (_: IllegalArgumentException) { throw Failure(Problem.SERVER) }

    private fun adopt(m: CrewMembership) {
        val p = profile()
        sentProfile = null
        watched = false
        failures = 0
        lastAttempt = Double.NEGATIVE_INFINITY
        _state.update { it.copy(membership = m, members = listOf(CrewMember(m.memberID, p.name, p.color)), notice = null, isOffline = false) }
        save()
        forgetRatings()
    }

    private fun forget(m: CrewMembership) {
        if (_state.value.membership != m) return
        _state.update { it.copy(membership = null, members = emptyList(), myMeet = null) }
        save()
        forgetRatings()
    }

    private fun load(): State {
        val s = file?.let { runCatching { json.decodeFromString(Stored.serializer(), it.readText()) }.getOrNull() } ?: return State(clock = now())
        ratingsFile?.let { runCatching { json.decodeFromString(RatingState.serializer(), it.readText()) }.getOrNull() }
            ?.takeIf { it.crewID == s.membership?.crewID }?.let { ratingState = it }
        return State(s.membership, s.members, s.isHidden, clock = now(), myMeet = s.myMeet, friendRatings = ratingState.friends)
    }

    private fun save() {
        val s = _state.value
        file?.let { write(it, Stored.serializer(), Stored(s.membership, s.members, s.isHidden, s.myMeet)) }
    }

    private fun <T> write(f: File, serializer: kotlinx.serialization.KSerializer<T>, value: T) {
        runCatching {
            f.parentFile?.mkdirs()
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(json.encodeToString(serializer, value))
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    private companion object {
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    }
}
