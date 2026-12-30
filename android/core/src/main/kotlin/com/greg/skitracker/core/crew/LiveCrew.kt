package com.greg.skitracker.core.crew

import com.greg.skitracker.core.domain.GeoPoint
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.round

/**
 * Freunde, die ihre Position teilen (wie `LiveCrew.swift`). Auf dem Server und in den Klassennamen heißt eine Verbindung weiter „Crew“,
 * in der App gibt es nur Freunde. Alles, was der Server bekommt, ist hier schon
 * verschlüsselt. Format und Ablauf: `docs/formats.md`, `docs/features/live-crew.md`.
 */
object CrewServer {
    /** Adresse des eigenen Servers (`server/`, Cloudflare). */
    const val URL = "https://skitracker-crew.skitracker-crew-server.workers.dev"
}

/** Base64url ohne Auffüllzeichen, wie im Link und auf dem Server. */
object Base64Url {
    private val random = SecureRandom()
    fun encode(data: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(data)
    fun decode(text: String): ByteArray? = runCatching { Base64.getUrlDecoder().decode(text) }.getOrNull()
    fun random(bytes: Int): String = encode(ByteArray(bytes).also { random.nextBytes(it) })
}

/** Mitgliedschaft dieses Handys: ersetzt das Konto. Bleibt nur auf dem Gerät. */
@Serializable
data class CrewMembership(
    val crewID: String,
    /** Gemeinsamer Schlüssel der Crew (AES-256). Kennt nur, wer eingeladen wurde, nie der Server. */
    val key: String,
    val memberID: String,
    /** Beweist dem Server, dass dieses Handy das Mitglied ist. */
    val secret: String,
) {
    val authorization: String get() = "Bearer $memberID.$secret"

    companion object {
        fun founding() = CrewMembership(Base64Url.random(16), Base64Url.random(32), Base64Url.random(16), Base64Url.random(32))
        fun joining(invite: CrewInvite) = CrewMembership(invite.crewID, invite.key, Base64Url.random(16), Base64Url.random(32))
    }
}

/** Einladung im Link oder QR-Code: `https://<server>/j#1.<crew>.<schlüssel>.<code>`. [code] gilt 24 Stunden und einmal. */
data class CrewInvite(val crewID: String, val key: String, val code: String) {
    fun link(server: String = CrewServer.URL) = "$server/j#1.$crewID.$key.$code"

    companion object {
        private val pattern = Regex("(?:^|[^A-Za-z0-9_.-])1\\.([A-Za-z0-9_-]{22})\\.([A-Za-z0-9_-]{43})\\.([A-Za-z0-9_-]{22})(?![A-Za-z0-9_-])")

        /** Findet die Einladung in einem Link oder in einer ganzen Nachricht. */
        fun parse(text: String): CrewInvite? {
            val (crew, key, code) = pattern.find(text)?.destructured ?: return null
            return if (Base64Url.decode(key)?.size == 32) CrewInvite(crew, key, code) else null
        }
    }
}

/** Name und Farbe eines Mitglieds. */
@Serializable
data class CrewProfile(
    val name: String,
    val color: String = "#3A5BF0",
    /** Von diesem Mitglied gesetzter Treffpunkt. */
    val meet: CrewMeetingPoint? = null,
    /** Winter- und Tageswerte (seit iOS 4.3); null = nicht geteilt oder ältere Version. */
    val stats: CrewStats? = null,
    /** Bleibt je Handy gleich: Daran erkennt ein Freund, dass er dich schon hat. Fehlt in älteren Versionen. */
    val pid: String? = null,
) {
    companion object {
        const val MAX_NAME = 40
        /** Ein Familien-Emoji braucht 25 Byte; das ganze verschlüsselte Profil darf beim Server nur 1400 Zeichen haben. */
        const val MAX_NAME_BYTES = 160

        fun of(name: String, color: String, meet: CrewMeetingPoint? = null, stats: CrewStats? = null, pid: String? = null) =
            CrewProfile(limit(name.trim(), MAX_NAME).ifEmpty { "?" }, color, meet, stats, pid?.takeIf { it.length in 1..22 })

        /**
         * Höchstens [count] Zeichen (wie Swift: ein Emoji mit allem Drum und Dran zählt als eins) und höchstens
         * [bytes] Byte UTF-8, ohne ein Zeichen zu zerteilen.
         */
        fun limit(text: String, count: Int, bytes: Int = MAX_NAME_BYTES): String {
            val it = java.text.BreakIterator.getCharacterInstance()
            it.setText(text)
            val ends = ArrayList<Int>()
            var end = it.next()
            while (end != java.text.BreakIterator.DONE && ends.size < count) { ends += end; end = it.next() }
            var k = ends.size
            while (k > 0 && text.substring(0, ends[k - 1]).toByteArray().size > bytes) k--
            return if (k == 0) "" else text.substring(0, ends[k - 1])
        }
    }
}

/** Treffpunkt. Steckt verschlüsselt im Profil dessen, der ihn gesetzt hat; der Server merkt nichts davon. */
@Serializable
data class CrewMeetingPoint(
    /** Wann gesetzt, s seit 1970. Der neueste gilt. */
    val t: Double,
    /** Ort; fehlt er, ist der Treffpunkt aufgehoben. */
    val lat: Double? = null,
    val lon: Double? = null,
    val title: String = "",
    /** Ausgemachte Uhrzeit, s seit 1970. */
    val at: Double? = null,
) {
    val point: GeoPoint?
        get() {
            val la = lat ?: return null
            val lo = lon ?: return null
            return if (la in -90.0..90.0 && lo in -180.0..180.0) GeoPoint(la, lo) else null
        }

    companion object {
        const val MAX_TITLE = 40
        /** So lange bleibt ein Treffpunkt stehen, wenn ihn niemand aufhebt, s. */
        const val MAX_AGE = 10 * 3600.0

        fun set(now: Double, point: GeoPoint?, title: String, at: Double? = null) = CrewMeetingPoint(
            round(now), point?.let { round(it.latitude * 1e5) / 1e5 }, point?.let { round(it.longitude * 1e5) / 1e5 },
            CrewProfile.limit(title, MAX_TITLE), at?.let { round(it) },
        )

        /**
         * Der neueste gültige Treffpunkt aus deinem und denen deiner Freunde. Hast du deinen danach aufgehoben ([mine] ohne Ort),
         * bleiben die älteren bei dir weg; was ein Freund aufhebt, gilt nur für seinen eigenen.
         */
        fun current(mine: CrewMeetingPoint?, friends: List<CrewMeetingPoint>, now: Double): CrewMeetingPoint? {
            val newest = (friends + listOfNotNull(mine)).filter { it.point != null }.maxByOrNull { it.t } ?: return null
            if (mine != null && mine.point == null && newest.t <= mine.t) return null
            val start = max(newest.t, newest.at ?: 0.0)
            return if (now - start < MAX_AGE) newest else null
        }
    }
}

/** Eine geteilte Position. [t] = Zeitpunkt der Messung (s seit 1970), [speed] in m/s, [activity] = run, lift oder idle. */
@Serializable
data class CrewPosition(
    val t: Double, val lat: Double, val lon: Double, val speed: Double = 0.0, val activity: String = IDLE,
    /** Unbeantworteter Sturz-Hinweis: Zeitpunkt, s seit 1970. Fehlt im Normalfall. */
    val fall: Double? = null,
) {
    val point: GeoPoint get() = GeoPoint(lat, lon)

    companion object {
        const val RUN = "run"
        const val LIFT = "lift"
        const val IDLE = "idle"

        fun of(time: Double, point: GeoPoint, speed: Double, activity: String, fall: Double? = null) = CrewPosition(
            round(time), round(point.latitude * 1e5) / 1e5, round(point.longitude * 1e5) / 1e5, round(max(0.0, speed) * 10) / 10, activity,
            fall?.let { round(it) },
        )
    }
}

/**
 * Ver- und Entschlüsseln: AES-256-GCM, Ergebnis `base64url(Nonce 12 | Text | Prüfsumme 16)`. Crew, Mitglied und Art
 * sind mit eingerechnet, der Server kann also nichts unbemerkt vertauschen.
 */
class CrewSeal(membership: CrewMembership) {
    private val key = SecretKeySpec(requireNotNull(Base64Url.decode(membership.key)).also { require(it.size == 32) }, "AES")
    private val crewID = membership.crewID

    private fun cipher(mode: Int, nonce: ByteArray, kind: String, member: String) = Cipher.getInstance("AES/GCM/NoPadding").apply {
        init(mode, key, GCMParameterSpec(128, nonce))
        updateAAD("skitracker-crew-1|$crewID|$member|$kind".toByteArray())
    }

    /** Nonce, verschlüsselte Bytes, Prüfsumme. */
    fun sealBytes(data: ByteArray, kind: String, member: String): ByteArray {
        val nonce = ByteArray(12).also { random.nextBytes(it) }
        return nonce + cipher(Cipher.ENCRYPT_MODE, nonce, kind, member).doFinal(data)
    }

    fun openBytes(data: ByteArray, kind: String, member: String): ByteArray? =
        runCatching { cipher(Cipher.DECRYPT_MODE, data.copyOf(12), kind, member).doFinal(data, 12, data.size - 12) }.getOrNull()

    internal fun <T> seal(value: T, serializer: KSerializer<T>, kind: String, member: String): String =
        Base64Url.encode(sealBytes(json.encodeToString(serializer, value).toByteArray(), kind, member))

    internal fun <T> open(blob: String, serializer: KSerializer<T>, kind: String, member: String): T? = runCatching {
        json.decodeFromString(serializer, openBytes(Base64Url.decode(blob)!!, kind, member)!!.decodeToString())
    }.getOrNull()

    fun sealProfile(p: CrewProfile, member: String) = seal(p, CrewProfile.serializer(), "profile", member)
    fun sealPosition(p: CrewPosition, member: String) = seal(p, CrewPosition.serializer(), "position", member)
    fun sealRatings(b: RatingBook, member: String) = seal(b, RatingBook.Json, "ratings", member)
    fun openRatings(blob: String, member: String) = open(blob, RatingBook.Json, "ratings", member)
    fun openProfile(blob: String, member: String) = open(blob, CrewProfile.serializer(), "profile", member)?.let { CrewProfile.of(it.name, it.color, it.meet, it.stats, it.pid) }
    fun openPosition(blob: String, member: String) = open(blob, CrewPosition.serializer(), "position", member)
        ?.takeIf { it.lat in -90.0..90.0 && it.lon in -180.0..180.0 }

    internal companion object {
        val random = SecureRandom()
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false; coerceInputValues = true }
    }
}

/** Ein Freund (oder du selbst), wie ihn die App anzeigt. */
@Serializable
data class CrewMember(
    val id: String,
    val name: String,
    val color: String,
    val position: CrewPosition? = null,
    /** Wann die Position beim Server ankam (in der Uhr dieses Handys), s. */
    val updated: Double? = null,
    val meet: CrewMeetingPoint? = null,
    val stats: CrewStats? = null,
    /** Gleich über alle Verbindungen zu dieser Person ([CrewProfile.pid]); null bei älteren Versionen. */
    val person: String? = null,
) {
    /** Sturz, auf dessen „Alles in Ordnung?“ niemand geantwortet hat; alte Meldungen zählen nicht mehr. */
    fun fallTime(now: Double): Double? {
        val t = position?.fall ?: return null
        val age = age(now) ?: return null
        return if (age < 3600) t else null
    }

    val initial: String get() = name.firstOrNull()?.uppercase() ?: "?"
    fun age(now: Double): Double? = updated?.let { max(0.0, now - it) }

    /** Auch ohne Netz nie älter als einen Tag anzeigen. */
    fun shownPosition(now: Double): CrewPosition? = position?.takeIf { (age(now) ?: Double.POSITIVE_INFINITY) < MAX_AGE }

    /** Was der Freund gerade macht, bei alten Positionen nur, wie alt sie sind. */
    fun statusText(now: Double): String {
        val p = shownPosition(now) ?: return "kein Standort"
        val age = age(now) ?: return "kein Standort"
        if (age > LIVE_AGE) {
            val minutes = max(1, (age / 60).toInt())
            return if (minutes < 60) "vor $minutes min" else "vor ${minutes / 60} h"
        }
        return when (p.activity) {
            CrewPosition.LIFT -> "im Lift"
            CrewPosition.RUN -> "${Math.round(p.speed * 3.6)} km/h"
            else -> "macht Pause"
        }
    }

    companion object {
        /** Bis zu diesem Alter gilt eine Position als live (gesendet wird mindestens jede Minute). */
        const val LIVE_AGE = 100.0
        const val MAX_AGE = 24 * 3600.0
    }
}

/** Wann gesendet und abgerufen wird, s. Selten, wenn niemand zuschaut (Akku, Gratis-Limit des Servers). */
data class CrewSyncPolicy(
    /** Jemand hat die Karte offen (ich oder ein Freund). */
    val liveInterval: Double = 15.0,
    val quietInterval: Double = 60.0,
    /** Einladung ist auf dem Bildschirm: neue Mitglieder sofort zeigen. */
    val inviteInterval: Double = 4.0,
    val maxInterval: Double = 300.0,
) {
    fun interval(watching: Boolean, watched: Boolean, inviting: Boolean, failures: Int): Double {
        val base = if (inviting) inviteInterval else if (watching || watched) liveInterval else quietInterval
        // Kein Netz am Berg: immer seltener versuchen, mit offener Karte aber höchstens eine Minute warten
        return min(base * 2.0.pow(min(failures, 6)), if (watching || inviting) quietInterval else maxInterval)
    }
}

/** Netzwerk der Live-Crew (im Test ersetzbar). Wirft bei fehlendem Netz. */
fun interface CrewTransport {
    data class Reply(val status: Int, val body: String)
    suspend fun send(method: String, path: String, authorization: String, body: String?): Reply
}
