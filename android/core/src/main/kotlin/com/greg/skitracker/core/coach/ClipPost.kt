package com.greg.skitracker.core.coach

import com.greg.skitracker.core.crew.Base64Url
import com.greg.skitracker.core.crew.CrewMembership
import com.greg.skitracker.core.crew.CrewSeal
import com.greg.skitracker.core.crew.CrewServer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URI
import java.nio.ByteBuffer
import java.util.UUID

/** Eine Anfrage an den Crew-Server mit rohen Bytes. */
fun interface ClipTransport {
    class Reply(val status: Int, val body: ByteArray)
    /** Wirft bei fehlendem Netz. [json] = Inhalt ist JSON, sonst ein verschlüsseltes Stück Video. */
    suspend fun send(method: String, path: String, authorization: String, body: ByteArray?, json: Boolean): Reply
}

class HttpClipTransport(private val server: String = CrewServer.URL) : ClipTransport {
    override suspend fun send(method: String, path: String, authorization: String, body: ByteArray?, json: Boolean) = withContext(Dispatchers.IO) {
        val c = URI("$server/$path").toURL().openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 12_000
            c.readTimeout = 60_000   // 1 MiB darf am Berg dauern
            c.useCaches = false
            c.instanceFollowRedirects = false
            c.setRequestProperty("Authorization", authorization)
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", if (json) "application/json" else "application/octet-stream")
                c.setFixedLengthStreamingMode(body.size)
                c.outputStream.use { it.write(body) }
            }
            val status = c.responseCode
            ClipTransport.Reply(status, (if (status < 400) c.inputStream else c.errorStream)?.use { it.readBytes() } ?: ByteArray(0))
        } finally {
            c.disconnect()
        }
    }
}

/**
 * Clips Ende-zu-Ende verschlüsselt über den Crew-Server schicken und abholen, in Stücken von 1 MiB. Bricht das Netz ab,
 * geht es beim nächsten Mal beim fehlenden Stück weiter. Format: `docs/formats.md`.
 */
class ClipPost(private val transport: ClipTransport = HttpClipTransport(), private val pause: Long = 5_000) {
    enum class Problem {
        OFFLINE, SERVER,
        /** Der Server kennt Clips noch nicht. */
        UNSUPPORTED,
        NOT_MEMBER, NO_RECIPIENT, FULL, TOO_BIG,
        /** Der Clip liegt nicht mehr auf dem Server. */
        GONE, BROKEN,
    }

    class Failure(val problem: Problem) : IOException(problem.name)

    /** Ein Clip, der auf dieses Handy wartet. */
    class Incoming(val id: String, val from: String, val parts: Int, val header: ClipHeader, val size: Long)

    @Serializable private data class Info(val header: ClipHeader, val size: Long)
    @Serializable private data class HaveReply(val have: List<Int>)
    @Serializable private data class InboxReply(val clips: List<Item>) {
        @Serializable data class Item(val id: String, val from: String, val parts: Int, val info: String)
    }
    @Serializable private data class ErrorReply(val error: String)

    suspend fun send(m: CrewMembership, header: ClipHeader, to: String, video: File, onProgress: (Double) -> Unit = {}) {
        val size = video.length()
        val parts = parts(size)
        if (size <= 0) throw Failure(Problem.BROKEN)
        if (parts > MAX_PARTS) throw Failure(Problem.TOO_BIG)
        val id = clipID(header.id) ?: throw Failure(Problem.BROKEN)
        val seal = CrewSeal(m)
        val body = json.encodeToString(
            kotlinx.serialization.json.JsonObject.serializer(),
            buildJsonObject { put("id", id); put("to", to); put("parts", parts); put("info", seal.seal(Info(header, size), Info.serializer(), "clip.$id", m.memberID)) },
        ).toByteArray()
        val have = try {
            announce(m, body)
        } catch (e: ClipExists) {   // früher an jemand anderen geschickt
            discard(m, id)
            try { announce(m, body) } catch (_: ClipExists) { throw Failure(Problem.SERVER) }
        }.toMutableSet()
        onProgress(have.size.toDouble() / parts)
        RandomAccessFile(video, "r").use { file ->
            for (n in 0 until parts) {
                if (n in have) continue
                val data = ByteArray(partLength(n, size))
                file.seek(n * PART)
                file.readFully(data)
                request("PUT", "/$id/$n", m, seal.sealBytes(data, "clip.$id.$n", m.memberID), json = false)
                have += n
                onProgress(have.size.toDouble() / parts)
            }
        }
    }

    /** Was auf dieses Handy wartet. Unlesbares fehlt; der Server räumt es nach 7 Tagen weg. */
    suspend fun inbox(m: CrewMembership): List<Incoming> {
        val seal = CrewSeal(m)
        return decode(InboxReply.serializer(), request("GET", "", m)).clips.mapNotNull { c ->
            val info = seal.open(c.info, Info.serializer(), "clip.${c.id}", c.from) ?: return@mapNotNull null
            if (info.size <= 0 || parts(info.size) != c.parts || clipID(info.header.id) != c.id || runCatching { ClipFile.check(info.header) }.isFailure) return@mapNotNull null
            Incoming(c.id, c.from, c.parts, info.header, info.size)
        }
    }

    /** Schreibt das Video nach [target]; was von einem früheren Versuch schon da ist, bleibt. */
    suspend fun fetch(m: CrewMembership, clip: Incoming, target: File, onProgress: (Double) -> Unit = {}) {
        val seal = CrewSeal(m)
        RandomAccessFile(target, "rw").use { file ->
            val first = if (file.length() == clip.size) clip.parts else (file.length() / PART).toInt().coerceAtMost(clip.parts - 1)
            for (n in first until clip.parts) {
                onProgress(n.toDouble() / clip.parts)
                val data = seal.openBytes(request("GET", "/${clip.id}/$n", m), "clip.${clip.id}.$n", clip.from)
                if (data == null || data.size != partLength(n, clip.size)) throw Failure(Problem.BROKEN)
                file.setLength(n * PART)
                file.seek(n * PART)
                file.write(data)
            }
        }
    }

    /** Vom Server löschen: angekommen oder zurückgezogen. */
    suspend fun discard(m: CrewMembership, id: String) { request("DELETE", "/$id", m) }

    private class ClipExists : IOException()

    private suspend fun announce(m: CrewMembership, body: ByteArray) = decode(HaveReply.serializer(), request("POST", "", m, body)).have

    private suspend fun request(method: String, path: String, m: CrewMembership, body: ByteArray? = null, json: Boolean = true): ByteArray {
        var tries = 0
        while (true) {
            currentCoroutineContext().ensureActive()
            val reply = try {
                transport.send(method, "v1/crews/${m.crewID}/clips$path", m.authorization, body, json)
            } catch (e: CancellationException) {
                throw e
            } catch (_: IOException) {
                if (++tries >= 3) throw Failure(Problem.OFFLINE)
                delay(pause)
                continue
            }
            if (reply.status in 200..299) return reply.body
            // Nur eindeutige Antworten des eigenen Servers zählen, nicht z. B. die Anmeldeseite eines Hotel-WLANs
            when (runCatching { Companion.json.decodeFromString(ErrorReply.serializer(), reply.body.decodeToString()).error }.getOrNull()) {
                "slow_down" -> if (++tries >= 8) throw Failure(Problem.SERVER) else { delay(pause * 2); continue }
                "not_a_member", "crew_not_found" -> throw Failure(Problem.NOT_MEMBER)
                "no_recipient" -> throw Failure(Problem.NO_RECIPIENT)
                "clips_full" -> throw Failure(Problem.FULL)
                "clip_exists" -> throw ClipExists()
                "no_clip" -> throw Failure(Problem.GONE)
                "not_found" -> throw Failure(Problem.UNSUPPORTED)
                else -> throw Failure(Problem.SERVER)
            }
        }
    }

    private fun <T> decode(serializer: KSerializer<T>, body: ByteArray): T =
        try { json.decodeFromString(serializer, body.decodeToString()) } catch (_: IllegalArgumentException) { throw Failure(Problem.SERVER) }

    companion object {
        const val PART = 1_048_576L
        const val MAX_PARTS = 64
        private val json = Json { ignoreUnknownKeys = true }

        fun parts(size: Long): Int = ((size + PART - 1) / PART).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        private fun partLength(n: Int, size: Long) = minOf(PART, size - n * PART).toInt()

        /** Kennung auf dem Server: die 16 Byte der UUID aus dem Clip-Kopf. */
        fun clipID(id: String): String? = runCatching { UUID.fromString(id) }.getOrNull()?.takeIf { it.toString().equals(id, ignoreCase = true) }
            ?.let { Base64Url.encode(ByteBuffer.allocate(16).putLong(it.mostSignificantBits).putLong(it.leastSignificantBits).array()) }
    }
}
