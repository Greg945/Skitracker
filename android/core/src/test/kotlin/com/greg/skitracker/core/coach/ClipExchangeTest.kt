package com.greg.skitracker.core.coach

import com.greg.skitracker.core.crew.CrewInvite
import com.greg.skitracker.core.crew.CrewMembership
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import kotlin.random.Random

class ClipExchangeTest {
    @get:Rule val folder = TemporaryFolder()

    private val filmer = CrewMembership.founding()
    private val rider = CrewMembership.joining(CrewInvite(filmer.crewID, filmer.key, "x"))
    private val third = CrewMembership.joining(CrewInvite(filmer.crewID, filmer.key, "y"))
    private val server = MemoryClipServer(listOf(filmer, rider, third))
    private val video = Random(1).nextBytes((2.5 * ClipPost.PART).toInt())
    private val id = "0f8fad5b-d9cb-469f-a165-70867728950e"
    private var time = 1_000.0

    private inner class Phone(val me: CrewMembership?, name: String, val others: List<CrewMembership> = emptyList()) {
        val store = CoachStore(folder.newFolder(name))
        val got = ArrayList<Pair<String, String>>()
        var shrinks = 0
        val exchange = ClipExchange(store, ClipPost(server, pause = 0), { others + listOfNotNull(me) }, { from, to -> shrinks++; from.copyTo(to) }, { e, from -> got += e.id to from }, { time })

        fun film(to: CrewMembership, name: String = "Anna") {
            val file = File(folder.root, "film.mp4").apply { writeBytes(video) }
            store.add(ClipHeader(id, 1_798_000_000.0, 12.0, 0.03, 47.0, 10.3, "Greg"), file, delivery = ClipDelivery(filmer.crewID, to.memberID, name))
        }
        val delivery get() = store.entry(id)?.delivery
    }

    @Test fun clipArrivesByItself() = runBlocking {
        val a = Phone(filmer, "a"); val b = Phone(rider, "b"); val c = Phone(third, "c")
        a.film(rider)
        a.exchange.run()
        assertTrue(a.delivery!!.sent)
        assertFalse(a.store.outgoing(id).exists())
        assertFalse(a.exchange.hasOutgoing)
        // Der Server sieht nichts vom Video
        assertFalse(server.clips.values.single().pieces.values.any { it.copyOfRange(12, 40).contentEquals(video.copyOf(28)) })
        c.exchange.run()
        assertTrue(c.store.entries.value.isEmpty())
        b.exchange.run()
        assertEquals(listOf(id to filmer.memberID), b.got)
        val entry = b.store.entry(id)!!
        assertTrue(entry.received)
        assertEquals("Greg", entry.header.filmer)
        assertArrayEquals(video, b.store.video(id).readBytes())
        assertTrue(server.clips.isEmpty())
        assertTrue(b.store.directory.listFiles()!!.none { it.name.startsWith("inbox-") })
    }

    @Test fun continuesAfterLostNetwork() = runBlocking {
        val a = Phone(filmer, "a"); val b = Phone(rider, "b")
        a.film(rider)
        server.failAfter = 3   // Ankündigung und zwei Stücke
        a.exchange.run()
        assertEquals(ClipPost.Problem.OFFLINE, a.exchange.state.value.waitingFor)
        assertTrue(a.delivery!!.isWaiting)
        assertTrue(a.exchange.retryIn!! > 20)
        server.failAfter = null
        a.exchange.run()   // Wartezeit läuft noch
        assertTrue(a.delivery!!.isWaiting)
        b.exchange.run()   // noch nicht vollständig
        assertTrue(b.got.isEmpty())
        time += 31
        a.exchange.run()
        assertTrue(a.delivery!!.sent)
        assertEquals(1, a.shrinks)
        assertEquals(3, server.uploads)
        time += 60
        server.failAfter = 2   // Liste und ein Stück
        b.exchange.run()
        assertTrue(b.got.isEmpty())
        assertNotNull(b.exchange.retryIn)
        server.failAfter = null
        server.downloads = 0
        b.exchange.run(force = true)
        assertEquals(2, server.downloads)
        assertArrayEquals(video, b.store.video(id).readBytes())
    }

    @Test fun oldServerKeepsTheClipWaiting() = runBlocking {
        val a = Phone(filmer, "a")
        a.film(rider)
        server.old = true
        a.exchange.run()
        assertEquals(ClipPost.Problem.UNSUPPORTED, a.exchange.state.value.waitingFor)
        assertTrue(a.delivery!!.isWaiting)
        // Wer nichts schickt, fragt beim alten Server nicht ständig nach
        val b = Phone(rider, "b")
        b.exchange.run()
        assertNull(b.exchange.retryIn)
        server.old = false
        a.exchange.run(force = true)
        assertTrue(a.delivery!!.sent)
        assertNull(a.exchange.state.value.waitingFor)
    }

    @Test fun recipientLeftOrChanged() = runBlocking {
        val a = Phone(filmer, "a")
        a.film(CrewMembership.founding())
        a.exchange.run()
        assertEquals("Du bist mit Anna nicht mehr befreundet.", a.delivery!!.problem)
        // An jemand anderen, während noch ein halber Clip für den ersten liegt
        a.store.update(id) { it.copy(delivery = ClipDelivery(filmer.crewID, rider.memberID, "Anna")) }
        server.failAfter = 2
        a.exchange.run()
        server.failAfter = null
        a.store.update(id) { it.copy(delivery = ClipDelivery(filmer.crewID, third.memberID, "Ben")) }
        a.exchange.run(force = true)
        assertTrue(a.delivery!!.sent)
        assertEquals(third.memberID, server.clips.values.single().to)
        // Ohne Freunde geht nichts mehr weg
        val b = Phone(null, "b")
        b.film(rider)
        b.exchange.run()
        assertNotNull(b.delivery!!.problem)
    }

    /** Jeder Freund hat seine eigene Verbindung; ist eine davon schon weg, kommt der Clip über die andere trotzdem. */
    @Test fun findsTheRightFriendAmongMany() = runBlocking {
        val gone = CrewMembership.founding()
        val a = Phone(filmer, "a", others = listOf(gone)); val b = Phone(rider, "b", others = listOf(gone))
        a.film(rider)
        a.exchange.run()
        assertTrue(a.delivery!!.sent)
        b.exchange.run()
        assertEquals(listOf(id to filmer.memberID), b.got)
        // Über die beendete Verbindung geht nichts mehr, der Rest wartet deswegen nicht
        a.store.update(id) { it.copy(delivery = ClipDelivery(gone.crewID, gone.memberID, "Ben")) }
        a.exchange.run(force = true)
        assertEquals("Du bist mit Ben nicht mehr befreundet.", a.delivery!!.problem)
        assertNull(a.exchange.state.value.waitingFor)
    }

    @Test fun knownAndBrokenClipsAreClearedAway() = runBlocking {
        val a = Phone(filmer, "a"); val b = Phone(rider, "b")
        a.film(rider)
        a.exchange.run()
        val clip = server.clips.values.single()
        clip.pieces[1] = clip.pieces[1]!!.also { it[100] = (it[100] + 1).toByte() }
        b.exchange.run()
        assertTrue(b.got.isEmpty())
        assertTrue(server.clips.isEmpty())
        // Schon da: nur aufräumen
        a.store.update(id) { it.copy(delivery = it.delivery!!.copy(sent = false)) }
        a.exchange.run()
        b.exchange.run(force = true)
        a.store.update(id) { it.copy(delivery = it.delivery!!.copy(sent = false)) }
        a.exchange.run()
        server.downloads = 0
        b.exchange.run(force = true)
        assertEquals(1, b.got.size)
        assertEquals(0, server.downloads)
        assertTrue(server.clips.isEmpty())
    }

    @Test fun deletingStopsTheUpload() = runBlocking {
        val a = Phone(filmer, "a")
        a.film(rider)
        server.onUpload = { a.store.delete(id) }
        a.exchange.run()
        assertTrue(server.clips.isEmpty())
        assertEquals(1, server.uploads)
        assertNull(a.exchange.retryIn)
    }

    @Test fun clipIDMatchesOtherPlatform() {
        assertEquals("D4-tW9nLRp-hZXCGdyiVDg", ClipPost.clipID(id))
        assertEquals("D4-tW9nLRp-hZXCGdyiVDg", ClipPost.clipID(id.uppercase()))
        assertNull(ClipPost.clipID("quatsch"))
        assertEquals(1, ClipPost.parts(1)); assertEquals(1, ClipPost.parts(ClipPost.PART)); assertEquals(2, ClipPost.parts(ClipPost.PART + 1))
    }
}

/** Verhält sich wie `server/src/crew.ts`, nur im Speicher. */
private class MemoryClipServer(members: List<CrewMembership>) : ClipTransport {
    class Clip(val from: String, val to: String, val parts: Int, val info: String) { val pieces = HashMap<Int, ByteArray>() }
    private val auth = members.associate { it.authorization to it.memberID }
    val clips = LinkedHashMap<String, Clip>()
    var failAfter: Int? = null
    var old = false
    var uploads = 0
    var downloads = 0
    var onUpload = {}

    override suspend fun send(method: String, path: String, authorization: String, body: ByteArray?, json: Boolean): ClipTransport.Reply {
        failAfter?.let { if (it <= 0) throw IOException("offline"); failAfter = it - 1 }
        if (old) return error(404, "not_found")
        val me = auth[authorization] ?: return error(403, "not_a_member")
        val rest = path.split("/").drop(4)
        val id = rest.getOrNull(0)
        val n = rest.getOrNull(1)?.toInt()
        return when {
            method == "POST" -> {
                val input = Json.parseToJsonElement(body!!.decodeToString()).jsonObject.mapValues { it.value.jsonPrimitive.content }
                if (input["to"] !in auth.values) return error(404, "no_recipient")
                assertTrue(input["info"]!!.length <= 1400)
                val clip = clips.getOrPut(input["id"]!!) { Clip(me, input["to"]!!, input["parts"]!!.toInt(), input["info"]!!) }
                if (clip.to != input["to"] || clip.parts != input["parts"]!!.toInt()) return error(409, "clip_exists")
                ok("""{"have":[${clip.pieces.keys.sorted().joinToString(",")}]}""")
            }
            method == "PUT" -> { clips[id]!!.pieces[n!!] = body!!; assertTrue(body.size <= ClipPost.PART + 28); uploads++; onUpload(); ok("{}") }
            method == "DELETE" -> { clips.remove(id); ok("{}") }
            n != null -> { downloads++; clips[id]?.takeIf { it.to == me }?.pieces?.get(n)?.let { ClipTransport.Reply(200, it) } ?: error(404, "no_clip") }
            else -> ok(clips.filter { it.value.to == me && it.value.pieces.size == it.value.parts }.entries.joinToString(",", """{"clips":[""", "]}") { (k, c) -> """{"id":"$k","from":"${c.from}","parts":${c.parts},"info":"${c.info}"}""" })
        }
    }

    private fun ok(text: String) = ClipTransport.Reply(200, text.toByteArray())
    private fun error(status: Int, text: String) = ClipTransport.Reply(status, """{"error":"$text"}""".toByteArray())
}
