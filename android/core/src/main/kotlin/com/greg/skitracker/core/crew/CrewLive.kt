package com.greg.skitracker.core.crew

import com.greg.skitracker.core.domain.GeoPoint
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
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
import java.security.MessageDigest
import kotlin.coroutines.cancellation.CancellationException

/** Eigenes Profilbild, wie es zu den Freunden geht: kleines JPEG und eine Kennung seines Inhalts. */
class SharedPhoto(val jpeg: ByteArray) {
    val stamp: String = Base64Url.encode(MessageDigest.getInstance("SHA-256").digest(jpeg).copyOf(12))

    companion object {
        /** So groß darf das JPEG höchstens sein (`PHOTO_BLOB` in server/src/index.ts). */
        const val MAX_BYTES = 60_000
        const val SIDE = 256
    }
}

/**
 * Deine Freunde (wie `CrewLiveService.swift`): einladen, annehmen, entfernen, eigene Position senden und ihre holen.
 * Gesendet wird nur, während ein Skitag läuft oder eine Ansicht mit Freunden offen ist ([tick]).
 *
 * Jede Freundschaft ist auf dem Server eine eigene kleine Gruppe („crew“) mit eigenem Schlüssel. Aus der Zeit der Crews kann es noch
 * eine Gruppe mit mehreren geben: Darin sind alle miteinander befreundet, bis jemand eine Freundschaft beendet.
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
        INVITE_FULL("Diese Einladung hat schon jemand anderes angenommen. Lass dir eine neue schicken."),
        ALREADY_FRIENDS("Ihr seid schon befreundet."),
        OWN_INVITE("Das ist deine eigene Einladung. Schick sie einem Freund."),
        TOO_MANY("Mehr als $MAX_FRIENDS Freunde gehen nicht. Entferne zuerst jemanden."),
        GONE("Diese Verbindung gibt es nicht mehr."),
        SERVER("Der Server antwortet gerade nicht richtig. Versuch es später noch einmal."),
    }

    class Failure(val problem: Problem) : IOException(problem.text)

    /** Einladung, die noch niemand angenommen hat. */
    @Serializable
    data class OpenInvite(
        /** null = Gruppe von früher, deren Codes diese App nicht kennt. */
        val code: String? = null,
        val expires: Double,
        /** Der Link ist schon bei jemandem; die nächste Person braucht einen eigenen. */
        val shared: Boolean = false,
    )

    /** Verbindung zu einem Freund (oder zu mehreren aus einer früheren Crew). */
    @Serializable
    data class Group(
        val membership: CrewMembership,
        /** Alle darin, auch du selbst. */
        val members: List<CrewMember> = emptyList(),
        val open: OpenInvite? = null,
        /** Kennung des Profilbilds, das hier zuletzt hochgeladen wurde. */
        val sentPhoto: String? = null,
        /** Geladene Profilbilder: Stand je Mitglied. */
        val photos: Map<String, Long> = emptyMap(),
    ) {
        val others: List<CrewMember> get() = members.filter { it.id != membership.memberID }
    }

    data class State(
        val groups: List<Group> = emptyList(),
        /** Bleibt auf diesem Handy immer gleich und steht im verschlüsselten Profil. Daran erkennen Freunde, dass sie dich schon haben. */
        val person: String = "",
        /** Unsichtbar: eigene Position wird nicht gesendet und auf dem Server gelöscht. */
        val isHidden: Boolean = false,
        /** Die letzten Versuche sind gescheitert (Funkloch). */
        val isOffline: Boolean = false,
        /** Hinweis, der stehen bleibt (z. B. ihr seid schon befreundet). */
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
        /** Alle Freunde, jeder nur einmal, auch wenn ihr über zwei Wege verbunden seid. */
        val friends: List<CrewMember> = groups.flatMap { it.others }.distinctBy { it.person ?: it.id }
        val hasFriends: Boolean get() = friends.isNotEmpty()

        /** Der gültige Treffpunkt, von dir oder einem Freund. */
        val meetingPoint: CrewMeetingPoint?
            get() = if (hasFriends) CrewMeetingPoint.current(myMeet, friends.mapNotNull { it.meet }, clock) else null

        /** Wer den gültigen Treffpunkt gesetzt hat; null = du. */
        val meetingHost: CrewMember?
            get() {
                val m = meetingPoint ?: return null
                return if (m == myMeet) null else friends.firstOrNull { it.meet == m }
            }

        /** Codes, die noch niemand benutzt hat. */
        val openCodes: Set<String> get() = groups.mapNotNullTo(HashSet()) { it.open?.code }

        fun membershipOf(friendID: String): CrewMembership? = groups.firstOrNull { g -> g.others.any { it.id == friendID } }?.membership
        fun photoVersion(friendID: String): Long? = groups.firstNotNullOfOrNull { it.photos[friendID] }
    }

    @Serializable
    private data class Stored(
        val groups: List<Group> = emptyList(), val person: String? = null, val isHidden: Boolean = false, val myMeet: CrewMeetingPoint? = null,
        /** Bis 4.94 (Build 143.15): die eine Crew. */
        val membership: CrewMembership? = null, val members: List<CrewMember> = emptyList(),
    )

    @Serializable
    private data class SyncReply(
        val watched: Boolean, val members: List<Member>,
        /** So viele Clips warten auf dieses Handy. */
        val clips: Int = 0,
        /** Offene Einladungen; fehlt beim alten Server. */
        val invites: Int? = null,
    ) {
        @Serializable
        data class Member(
            val id: String, val profile: String, val position: String? = null, val age: Double? = null,
            /** Stand der Bewertungen; fehlt bei keinen. */
            val ratings: Long? = null,
            /** Stand des Profilbilds; fehlt bei keinem. */
            val photo: Long? = null,
        )
    }

    @Serializable
    private data class RatingsReply(val members: List<Member>) {
        @Serializable
        data class Member(val id: String, val ratings: String, val version: Long)
    }

    @Serializable
    private data class RatingState(
        /** Zu dieser Gruppe gehört der Stand. */
        val crewID: String? = null,
        /** Stand je Mitglied beim letzten Abruf (auch der eigene). */
        val versions: Map<String, Long> = emptyMap(),
        val friends: Map<String, RatingBook> = emptyMap(),
        /** Was zuletzt hochgeladen wurde. */
        val sent: RatingBook? = null,
        /** Nur ganz außen: die Stände aller Gruppen. Fehlt in Dateien aus der Zeit der einen Crew. */
        val all: List<RatingState>? = null,
    )

    @Serializable private data class InviteReply(val code: String)
    @Serializable private data class PhotoReply(val photo: String, val version: Long)
    @Serializable private data class ErrorReply(val error: String)

    /** Was sich die App je Gruppe nur bis zum Beenden merkt. */
    private class Run {
        var lastAttempt = Double.NEGATIVE_INFINITY
        var failures = 0
        var watched = false
        var syncing = false
        var syncAgain = false
        var sentProfile: CrewProfile? = null
        var syncingRatings = false
        /** Nach einem Fehler erst dann wieder von selbst versuchen. */
        var retryRatingsAt = Double.NEGATIVE_INFINITY
        var syncingPhotos = false
        var retryPhotosAt = Double.NEGATIVE_INFINITY
    }

    private val runs = HashMap<String, Run>()
    private fun run(m: CrewMembership) = runs.getOrPut(m.crewID) { Run() }

    /** Bewertungen in eigener Datei: Sie ändern sich selten, der Rest mit jeder Position. */
    private val ratingsFile = file?.let { File(it.parentFile, "crew-ratings.json") }
    private val photoFolder = file?.let { File(it.parentFile, "friend-photos") }
    private var ratingStates = HashMap<String, RatingState>()

    private val _state = MutableStateFlow(load())
    val state: StateFlow<State> = _state.asStateFlow()

    // Von der App gesetzt
    @Volatile var isRecording: () -> Boolean = { false }
    @Volatile var profile: () -> CrewProfile = { CrewProfile("?") }
    /** Aktuelle Position oder null, wenn es keine frische gibt. Nie aus einem Replay. */
    @Volatile var currentPosition: () -> CrewPosition? = { null }
    /** Eigene Bewertungen für die Freunde; null = keine oder nicht geteilt. */
    @Volatile var ownRatings: () -> RatingBook? = { null }
    /** Eigenes Profilbild für die Freunde; null = keins. */
    @Volatile var ownPhoto: () -> SharedPhoto? = { null }
    /** Ein Freund antwortet nicht auf seinen Sturz-Hinweis (Freund, Zeitpunkt). */
    @Volatile var onFriendFall: ((CrewMember, Double) -> Unit)? = null
    /** Nach jedem gelungenen Abgleich, mit der Zahl der wartenden Clips. */
    @Volatile var onSynced: ((Int) -> Unit)? = null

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
    private val knownFalls = HashSet<String>()
    private var lastRatingsSync = Double.NEGATIVE_INFINITY
    private var ratingsUpload: Job? = null
    /** Gründung oder Beitritt, dessen Antwort verloren ging: Der nächste Versuch nimmt dieselbe Kennung. */
    private var foundAttempt: CrewMembership? = null
    private var joinAttempt: Pair<String, CrewMembership>? = null

    // Freunde

    /** Einladung für genau eine Person. Ein Code, den noch niemand bekommen hat, wird wieder gezeigt. */
    suspend fun makeInvite(): CrewInvite = withContext(thread) {
        val s = _state.value
        s.groups.firstOrNull { it.others.isEmpty() && it.open?.code != null && !it.open.shared && it.open.expires - now() > INVITE_TTL / 2 }
            ?.let { return@withContext CrewInvite(it.membership.crewID, it.membership.key, it.open!!.code!!) }
        if (s.friends.size >= MAX_FRIENDS) throw Failure(Problem.TOO_MANY)
        val m = foundAttempt ?: CrewMembership.founding().also { foundAttempt = it }
        request("PUT", "", m) { put("profile", CrewSeal(m).sealProfile(ownProfile(), m.memberID)); put("pair", true) }
        val code = decode(InviteReply.serializer(), request("POST", "/invites", m) {}).code
        foundAttempt = null
        _state.update { it.copy(groups = it.groups + Group(m, open = OpenInvite(code, now() + INVITE_TTL)), notice = null) }
        save()
        // Viele nie angenommene Einladungen: die ältesten zurückziehen
        val open = _state.value.groups.filter { it.open != null && it.others.isEmpty() }
        for (g in open.dropLast(MAX_OPEN)) scope.launch(thread) { quietlyLeave(g.membership) }
        CrewInvite(m.crewID, m.key, code)
    }

    /** Der Link wurde verschickt: Beim nächsten Mal gibt es einen neuen. */
    fun inviteShared(code: String) {
        scope.launch(thread) {
            _state.update { s -> s.copy(groups = s.groups.map { if (it.open?.code == code) it.copy(open = it.open.copy(shared = true)) else it }) }
            save()
        }
    }

    /** Einladung annehmen. Ist die Person schon ein Freund, bleibt alles, wie es war. */
    suspend fun join(invite: CrewInvite): Unit = withContext(thread) {
        knownInvite(invite)?.let { throw Failure(it) }
        if (_state.value.friends.size >= MAX_FRIENDS) throw Failure(Problem.TOO_MANY)
        val m = joinAttempt?.takeIf { it.first == invite.code }?.second ?: CrewMembership.joining(invite)
        joinAttempt = invite.code to m
        request("POST", "/join", m) {
            put("code", invite.code)
            put("profile", CrewSeal(m).sealProfile(ownProfile(), m.memberID))
        }
        joinAttempt = null
        _state.update { it.copy(groups = it.groups + Group(m, open = OpenInvite(expires = now() + INVITE_TTL)), notice = null) }
        save()
        sync(m)
        val people = others(m).mapNotNull { it.person }
        val before = _state.value.groups.filter { g -> g.membership != m && g.others.any { it.person in people } }
        if (people.isEmpty() || before.isEmpty()) return@withContext
        // Vielleicht hat die andere Seite die alte Freundschaft gerade beendet: erst nachsehen
        for (g in before) sync(g.membership)
        if (before.any { g -> others(g.membership).any { it.person in people } }) {
            quietlyLeave(m)
            throw Failure(Problem.ALREADY_FRIENDS)
        }
    }

    private fun others(m: CrewMembership) = _state.value.groups.firstOrNull { it.membership == m }?.others ?: emptyList()

    /** Freundschaft beenden, für beide Seiten. */
    suspend fun remove(friend: CrewMember) = withContext(thread) {
        fun CrewMember.isFriend() = id == friend.id || (person != null && person == friend.person)
        for (g in _state.value.groups) {
            val gone = g.others.filter { it.isFriend() }
            if (gone.isEmpty()) continue
            try {
                if (gone.size == g.others.size) request("DELETE", "/members/${g.membership.memberID}", g.membership, null)
                else for (f in gone) request("DELETE", "/friends/${f.id}", g.membership, null)
            } catch (e: Failure) {
                if (e.problem != Problem.GONE) throw e
            }
            if (gone.size == g.others.size) forget(g.membership) else change(g.membership) { x -> x.copy(members = x.members.filter { !it.isFriend() }) }
        }
        dropStale()
        save()
    }

    fun setHidden(hidden: Boolean) {
        _state.update { it.copy(isHidden = hidden) }
        scope.launch(thread) { save(); syncNow() }
    }

    fun setMeetingPoint(point: GeoPoint, title: String, at: Double?) = meet(CrewMeetingPoint.set(nextMeetStamp(), point, title, at))

    /** Eigener Treffpunkt: für alle Freunde aufgehoben. Der eines Freunds verschwindet nur bei dir. */
    fun clearMeetingPoint() = meet(CrewMeetingPoint.set(nextMeetStamp(), null, ""))

    private fun meet(m: CrewMeetingPoint) {
        _state.update { it.copy(myMeet = m) }
        scope.launch(thread) { save(); syncNow() }
    }

    /** Immer neuer als alle bekannten, auch wenn die Uhr eines Freundes vorgeht. */
    private fun nextMeetStamp(): Double = maxOf(now(), (_state.value.friends.mapNotNull { it.meet?.t }.maxOrNull() ?: 0.0) + 1)

    private fun reportFalls() {
        for (f in _state.value.friends) {
            val t = f.fallTime(now()) ?: continue
            if (knownFalls.add("${f.person ?: f.id}|$t")) onFriendFall?.invoke(f, t)
        }
    }

    /** Name, Farbe, Bild oder eigene Werte geändert. */
    fun profileChanged() { if (isWatching) scope.launch(thread) { syncNow() } }

    /** Link aus einer Nachricht, dem Browser oder von der Kamera. */
    fun open(text: String): Boolean {
        val invite = CrewInvite.parse(text) ?: return false
        val known = knownInvite(invite)
        _state.update { if (known != null) it.copy(notice = known.text) else it.copy(pendingInvite = invite, notice = null) }
        return true
    }

    private fun knownInvite(invite: CrewInvite): Problem? {
        val g = _state.value.groups.firstOrNull { it.membership.crewID == invite.crewID } ?: return null
        return if (g.others.isEmpty()) Problem.OWN_INVITE else Problem.ALREADY_FRIENDS
    }

    fun dismissInvite() = _state.update { it.copy(pendingInvite = null) }

    // Abgleich

    /** Alle paar Sekunden während der Aufzeichnung oder mit offener Karte: gleicht ab, wenn es Zeit ist. */
    fun tick() { if (_state.value.groups.isNotEmpty()) scope.launch(thread) { tickNow() } }

    private fun tickNow() {
        if (!(isWatching || isInviting || isRecording())) return
        fun late(g: Group): Double {
            val r = run(g.membership)
            // Offene Einladungen eilen nur, solange sie auf dem Bildschirm sind
            val waiting = g.others.isEmpty()
            return (now() - r.lastAttempt) / policy.interval(isWatching && !waiting, r.watched && !waiting, isInviting && waiting, r.failures)
        }
        val groups = _state.value.groups.filter { !run(it.membership).syncing }
        if (groups.none { late(it) >= 1 }) return
        // Was bald dran ist, gleich mit: Ein Funkkontakt für alle spart Akku
        for (g in groups) if (late(g) >= 0.75) scope.launch(thread) { sync(g.membership) }
    }

    private fun syncNow() {
        for (g in _state.value.groups) {
            val r = run(g.membership)
            if (r.syncing) r.syncAgain = true else scope.launch(thread) { sync(g.membership) }
        }
    }

    /** Gleicht mit allen Freunden ab. */
    suspend fun sync(): Unit = withContext(thread) { coroutineScope { for (g in _state.value.groups) launch { sync(g.membership) } } }

    private suspend fun sync(m: CrewMembership) {
        val r = run(m)
        val group = _state.value.groups.firstOrNull { it.membership == m } ?: return
        if (r.syncing) return
        val open = group.open
        if (open != null && group.others.isEmpty() && now() > open.expires) return quietlyLeave(m)   // nie angenommen
        val seal = CrewSeal(m)
        r.syncing = true
        r.lastAttempt = now()
        try {
            val hidden = _state.value.isHidden
            val profile = ownProfile().copy(meet = _state.value.myMeet)
            // Solange niemand da ist, braucht auch niemand die Position
            val position = if (hidden || group.others.isEmpty()) null else currentPosition()
            val text = request("POST", "/sync", m) {
                put("watching", isWatching)
                if (hidden) put("position", JsonNull)
                else if (position != null) put("position", seal.sealPosition(position, m.memberID))
                if (profile != r.sentProfile) put("profile", seal.sealProfile(profile, m.memberID))
            }
            val old = _state.value.groups.firstOrNull { it.membership == m } ?: return   // inzwischen beendet
            val reply = decode(SyncReply.serializer(), text)
            r.sentProfile = profile
            r.watched = reply.watched
            r.failures = 0
            val members = reply.members.map { member(it, seal, old.members) }
            val alone = members.none { it.id != m.memberID }
            if (alone && (old.open == null || (old.open.code != null && reply.invites == 0))) {
                // Die andere Seite hat die Freundschaft beendet, oder jemand hat den Code benutzt und war schon ein Freund
                return quietlyLeave(m)
            }
            if (alone.not() && old.others.isEmpty()) r.syncAgain = true   // neuer Freund: gleich die Position hinterher
            val new = old.copy(members = members, open = if (alone) old.open else null)
            if (new != old) { change(m) { new }; dropStale(); save() }
            reportFalls()
            onSynced?.invoke(reply.clips)
            if (alone) return
            // Bewertungen und Bilder nur holen, wenn sich etwas geändert hat und jemand hinschaut; eigene gehen auch aus der Tasche weg.
            val rated = ratingStates[m.crewID] ?: RatingState(m.crewID)
            val versions = reply.members.mapNotNull { x -> x.ratings?.let { x.id to it } }.toMap()
            if (((isWatching && versions != rated.versions) || ownRatings() != rated.sent) && now() >= r.retryRatingsAt) scope.launch(thread) { syncRatings(m) }
            val photos = reply.members.filter { it.id != m.memberID }.mapNotNull { x -> x.photo?.let { x.id to it } }.toMap()
            if (((isWatching && photos != new.photos) || ownPhoto()?.stamp != new.sentPhoto) && now() >= r.retryPhotosAt) scope.launch(thread) { syncPhotos(m, photos) }
        } catch (e: Failure) {
            if (e.problem == Problem.GONE) { forget(m); save() } else r.failures++
        } finally {
            r.syncing = false
            _state.update { s -> s.copy(clock = now(), isOffline = s.groups.isNotEmpty() && s.groups.all { run(it.membership).failures >= 2 }) }
            if (r.syncAgain) { r.syncAgain = false; scope.launch(thread) { sync(m) } }
        }
    }

    private fun ownProfile() = profile().copy(pid = _state.value.person)

    private fun member(r: SyncReply.Member, seal: CrewSeal, old: List<CrewMember>): CrewMember {
        val p = seal.openProfile(r.profile, r.id)
        val known = old.firstOrNull { it.id == r.id }
        val position = r.position?.let { seal.openPosition(it, r.id) }
        // Gleiche Position: Zeitpunkt behalten, sonst zittert er mit jeder Rundung
        val same = position != null && position == known?.position
        return CrewMember(
            r.id, p?.name ?: known?.name ?: "?", p?.color ?: known?.color ?: "#7A5CFF", position,
            if (position == null) null else if (same) known.updated else r.age?.let { now() - it },
            if (p == null) known?.meet else p.meet,
            if (p == null) known?.stats else p.stats,
            p?.pid ?: known?.person,
        )
    }

    // Bewertungen

    /** Eigene Bewertung geändert: gleich hochladen, aber mehrere Tipps hintereinander zusammen. */
    fun ratingsChanged() {
        if (!_state.value.hasFriends) return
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
        if (now() - lastRatingsSync >= 60) syncRatings(onlyDue = true)
    }

    /** Schickt die eigenen Bewertungen, wenn sie sich geändert haben, und holt die der anderen. */
    suspend fun syncRatings(onlyDue: Boolean = false): Unit = withContext(thread) {
        lastRatingsSync = now()
        coroutineScope {
            for (g in _state.value.groups) if (g.others.isNotEmpty() && (!onlyDue || now() >= run(g.membership).retryRatingsAt)) launch { syncRatings(g.membership) }
        }
    }

    private suspend fun syncRatings(m: CrewMembership) {
        val r = run(m)
        if (r.syncingRatings) return
        val seal = CrewSeal(m)
        r.syncingRatings = true
        try {
            do {   // Während der Anfrage kann noch eine Bewertung dazugekommen sein
                val own = ownRatings()
                val text = request("POST", "/ratings", m) {
                    if (own != ratingStates[m.crewID]?.sent) {
                        if (own == null) put("ratings", JsonNull) else put("ratings", seal.sealRatings(own, m.memberID))
                    }
                }
                if (_state.value.groups.none { it.membership == m }) return
                val reply = decode(RatingsReply.serializer(), text)
                val versions = reply.members.associate { it.id to it.version }
                val friends = reply.members.filter { it.id != m.memberID }
                    .mapNotNull { x -> seal.openRatings(x.ratings, x.id)?.let { x.id to it } }.toMap()
                // Kennt der Server die eigenen nicht (mehr), gehen sie beim nächsten Mal neu hin
                ratingStates[m.crewID] = RatingState(m.crewID, versions, friends, if (m.memberID in versions) own else null)
                publishRatings()
            } while (ownRatings() != own)
            r.retryRatingsAt = Double.NEGATIVE_INFINITY
        } catch (_: Failure) {
            // Eine beendete Freundschaft merkt der normale Abgleich; hier später noch einmal versuchen.
            r.retryRatingsAt = now() + 60
        } finally {
            r.syncingRatings = false
        }
    }

    private fun publishRatings() {
        _state.update { s -> s.copy(friendRatings = ratingStates.values.flatMap { it.friends.entries }.associate { it.key to it.value }) }
        ratingsFile?.let { write(it, RatingState.serializer(), RatingState(all = ratingStates.values.toList())) }
    }

    // Profilbilder

    /** Geladenes Profilbild eines Freunds. */
    fun photoFile(friendID: String): File? = if (ID.matches(friendID)) photoFolder?.let { File(it, "$friendID.jpg") } else null

    /** [wanted]: Stand der Bilder auf dem Server. */
    private suspend fun syncPhotos(m: CrewMembership, wanted: Map<String, Long>) {
        val r = run(m)
        if (r.syncingPhotos) return
        val seal = CrewSeal(m)
        r.syncingPhotos = true
        try {
            val own = ownPhoto()
            if (own?.stamp != _state.value.groups.firstOrNull { it.membership == m }?.sentPhoto) {
                request("POST", "/photos", m) {
                    if (own == null) put("photo", JsonNull) else put("photo", Base64Url.encode(seal.sealBytes(own.jpeg, "photo", m.memberID)))
                }
                change(m) { it.copy(sentPhoto = own?.stamp) }
            }
            if (isWatching) {
                val have = _state.value.groups.firstOrNull { it.membership == m }?.photos ?: return
                for (id in have.keys - wanted.keys) { photoFile(id)?.delete(); change(m) { it.copy(photos = it.photos - id) } }
                for ((id, version) in wanted) {
                    val file = photoFile(id) ?: continue
                    if (have[id] == version) continue
                    val reply = decode(PhotoReply.serializer(), request("GET", "/photos/$id", m, null))
                    val jpeg = Base64Url.decode(reply.photo)?.let { seal.openBytes(it, "photo", id) }
                    if (jpeg != null) writeBytes(file, jpeg)
                    // Auch ein unlesbares Bild merken, sonst käme es alle 15 s wieder
                    change(m) { it.copy(photos = it.photos + (id to version)) }
                }
            }
            save()
        } catch (_: Failure) {
            r.retryPhotosAt = now() + 120
            save()
        } finally {
            r.syncingPhotos = false
        }
    }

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
                "not_a_member", "crew_not_found" -> Problem.GONE
                "invite_expired" -> Problem.INVITE_EXPIRED
                "crew_full" -> Problem.INVITE_FULL
                else -> Problem.SERVER
            },
        )
    }

    private fun <T> decode(serializer: KSerializer<T>, text: String): T =
        try { json.decodeFromString(serializer, text) } catch (_: IllegalArgumentException) { throw Failure(Problem.SERVER) }

    private fun change(m: CrewMembership, f: (Group) -> Group) =
        _state.update { s -> s.copy(groups = s.groups.map { if (it.membership == m) f(it) else it }) }

    /** Hier vergessen und auf dem Server austragen. Klappt das nicht, räumt er nach einem Jahr selbst auf. */
    private suspend fun quietlyLeave(m: CrewMembership) {
        forget(m)
        save()
        try { request("DELETE", "/members/${m.memberID}", m, null) } catch (_: Failure) {}
    }

    private fun forget(m: CrewMembership) {
        _state.update { s -> s.copy(groups = s.groups.filter { it.membership != m }) }
        runs.remove(m.crewID)
        dropStale()
    }

    /** Bewertungen und Bilder von Leuten, die keine Freunde mehr sind. */
    private fun dropStale() {
        val ids = _state.value.groups.flatMapTo(HashSet()) { g -> g.others.map { it.id } }
        val crews = _state.value.groups.mapTo(HashSet()) { it.membership.crewID }
        val stale = ratingStates.values.any { it.crewID !in crews || it.friends.keys.any { id -> id !in ids } }
        if (stale) {
            ratingStates.keys.retainAll(crews)
            for ((k, v) in ratingStates.toMap()) ratingStates[k] = v.copy(friends = v.friends.filterKeys { it in ids }, versions = v.versions.filterKeys { it in ids })
            publishRatings()
        }
        photoFolder?.listFiles().orEmpty().filter { it.name.removeSuffix(".jpg") !in ids }.forEach { it.delete() }
    }

    private fun load(): State {
        val s = file?.let { runCatching { json.decodeFromString(Stored.serializer(), it.readText()) }.getOrNull() } ?: Stored()
        // Die frühere Crew: Wer darin war, ist ab jetzt ein Freund. War noch niemand da, bleibt sie einen Tag für verschickte Einladungen offen.
        val crew = s.membership?.takeIf { m -> s.groups.none { it.membership == m } }
            ?.let { m -> Group(m, s.members, if (s.members.any { it.id != m.memberID }) null else OpenInvite(expires = now() + INVITE_TTL)) }
        val groups = listOfNotNull(crew) + s.groups
        ratingsFile?.let { runCatching { json.decodeFromString(RatingState.serializer(), it.readText()) }.getOrNull() }?.let { r ->
            for (x in r.all ?: listOf(r)) if (x.crewID != null && groups.any { it.membership.crewID == x.crewID }) ratingStates[x.crewID] = x
        }
        val state = State(groups, s.person ?: Base64Url.random(16), s.isHidden, clock = now(), myMeet = s.myMeet,
            friendRatings = ratingStates.values.flatMap { it.friends.entries }.associate { it.key to it.value })
        if (s.person == null || crew != null) save(state)
        return state
    }

    private fun save(s: State = _state.value) {
        file?.let { write(it, Stored.serializer(), Stored(s.groups, s.person, s.isHidden, s.myMeet)) }
    }

    private fun <T> write(f: File, serializer: KSerializer<T>, value: T) = writeBytes(f, json.encodeToString(serializer, value).toByteArray())

    private fun writeBytes(f: File, bytes: ByteArray) {
        runCatching {
            f.parentFile?.mkdirs()
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeBytes(bytes)
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    companion object {
        const val MAX_FRIENDS = 20
        /** Eine Einladung gilt 24 Stunden (`INVITE_TTL` in server/src/crew.ts). */
        const val INVITE_TTL = 24 * 3600.0
        /** So viele Einladungen dürfen gleichzeitig offen sein. */
        const val MAX_OPEN = 8
        private val ID = Regex("[A-Za-z0-9_-]{22}")
        private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    }
}
