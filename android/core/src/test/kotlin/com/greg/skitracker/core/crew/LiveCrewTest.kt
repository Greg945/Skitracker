package com.greg.skitracker.core.crew

import com.greg.skitracker.core.domain.GeoPoint
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import org.junit.Assume.assumeTrue
import java.io.File
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Live-Crew: Link, Verschlüsselung, Sendeplan und Ablauf (wie `LiveCrewTests.swift`). */
class LiveCrewTest {
    // Gemeinsamer Datensatz mit iOS und docs/formats.md
    private val vector = CrewMembership("AQEBAQEBAQEBAQEBAQEBAQ", "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8", "AgICAgICAgICAgICAgICAg", "")
    private val profileBlob = "ZGVmZ2hpamtsbW5vMzmwBxSMdKQcODArcUdG3yGtamX5TslQhObtfbjl42rp1V6X5HzS_fMLQr76hO7haQ"
    private val positionBlob = "ZGVmZ2hpamtsbW5vMzmqREPYYacJW2vY4lVa0WCuZ36pVsdEieiUecmQiWr4hi7idiOrKs7CTArLbui8az79gwJwcBvUxYD0juLR437lr3f0cRl3_gHPPvVXbOBpKjX6VKtiGfDTxQ8"
    private val spot = CrewPosition.of(1_797_940_800.0, GeoPoint(46.98, 10.31), 12.0, CrewPosition.RUN)

    private fun live(transport: CrewTransport, name: String, file: File? = null, now: () -> Double = { System.currentTimeMillis() / 1000.0 }) =
        CrewLive(file, CoroutineScope(SupervisorJob() + Dispatchers.Default), transport, now = now).apply { profile = { CrewProfile.of(name, "#0E9F73") } }

    @Test
    fun newestMeetingPointWinsAndExpires() {
        val a = CrewMeetingPoint.set(1000.0, GeoPoint(47.0, 10.3), "Pardatschgrat")
        val b = CrewMeetingPoint.set(2000.0, GeoPoint(47.01, 10.29), "Idalp", at = 5000.0)
        assertEquals(b, CrewMeetingPoint.current(listOf(a, b), 3000.0))
        // Ein neuerer, leerer Eintrag hebt ihn auf
        val cleared = CrewMeetingPoint.set(2500.0, null, "")
        assertNull(CrewMeetingPoint.current(listOf(a, b, cleared), 3000.0))
        // Nach 10 h (ab der ausgemachten Uhrzeit) ist er weg
        assertNotNull(CrewMeetingPoint.current(listOf(b), 5000.0 + 9 * 3600))
        assertNull(CrewMeetingPoint.current(listOf(b), 5000.0 + 10 * 3600))
        assertEquals(40, CrewMeetingPoint.set(0.0, GeoPoint(47.0, 10.0), "x".repeat(80)).title.length)
    }

    @Test
    fun meetingPointAndFallTravelEncrypted() {
        val seal = CrewSeal(vector)
        val meet = CrewMeetingPoint.set(1_797_940_800.0, GeoPoint(46.98, 10.31), "Idalp")
        val profile = CrewProfile.of("Greg", "#0E9F73", meet)
        assertEquals(profile, seal.openProfile(seal.sealProfile(profile, vector.memberID), vector.memberID))
        val fallen = CrewPosition.of(1_797_940_800.0, GeoPoint(46.98, 10.31), 0.0, CrewPosition.IDLE, fall = 1_797_940_700.4)
        assertEquals(1_797_940_700.0, seal.openPosition(seal.sealPosition(fallen, vector.memberID), vector.memberID)?.fall)
        // Ohne Treffpunkt und Sturz fehlen die Felder ganz (wie auf iOS)
        assertFalse(CrewSeal.json.encodeToString(CrewPosition.serializer(), spot).contains("fall"))
        assertFalse(CrewSeal.json.encodeToString(CrewProfile.serializer(), CrewProfile.of("A", "#000000")).contains("meet"))
    }

    @Test
    fun crewSeesMeetingPointAndFall() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg")
        val anna = live(server, "Anna")
        anna.join(greg.makeInvite())
        var falls = 0
        greg.onFriendFall = { _, _ -> falls++ }
        greg.setMeetingPoint(GeoPoint(46.98, 10.31), "Idalp", null)
        delay(400)
        anna.currentPosition = { spot.copy(fall = spot.t - 120) }
        anna.sync()
        greg.sync()
        greg.sync()
        assertEquals("Idalp", anna.state.value.meetingPoint?.title)
        assertEquals("Greg", anna.state.value.meetingHost?.name)
        assertNull(greg.state.value.meetingHost)
        assertEquals(1, falls)
        anna.clearMeetingPoint()
        delay(400)
        greg.sync()
        assertNull(greg.state.value.meetingPoint)
    }

    @Test
    fun friendsSeeStatsUntilTheyAreSwitchedOff() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg")
        val anna = live(server, "Anna")
        var stats: CrewStats? = CrewStats(2026, runs = 88)
        anna.profile = { CrewProfile.of("Anna", "#0E9F73", stats = stats) }
        anna.join(greg.makeInvite())
        greg.sync()
        assertEquals(88, greg.state.value.friends.first().stats?.runs)
        stats = stats!!.copy(runs = 89)
        anna.sync(); greg.sync()
        assertEquals(89, greg.state.value.friends.first().stats?.runs)
        stats = null
        anna.sync(); greg.sync()
        assertNull(greg.state.value.friends.first().stats)
        assertEquals("Anna", greg.state.value.friends.first().name)
    }

    /** Der Server nimmt höchstens 1400 Zeichen je Profil, auch wenn alles darin so lang wie möglich ist. */
    @Test
    fun longestProfileFitsTheServer() {
        val seal = CrewSeal(vector)
        val long = "👨‍👩‍👧‍👦".repeat(40)
        val stats = CrewStats(2026).addingLive(1_797_940_800.0, 999_999, 99_999.0, 99_999_999.0, 33.33)
            .copy(descent = 9_999_999.0, pistes = 999, pisteTotal = 999, longestAirtime = 12.3, maxLean = 88.0)
        val profile = CrewProfile.of(long, "#0E9F73", CrewMeetingPoint.set(1_797_940_800.0, GeoPoint(46.98, 10.31), long, 1_797_944_400.0), stats)
        assertTrue(profile.name.toByteArray().size <= 160 && long.startsWith(profile.name))
        val blob = seal.sealProfile(profile, vector.memberID)
        assertTrue(blob.length <= 1400, "${blob.length}")
        assertEquals(profile, seal.openProfile(blob, vector.memberID))
    }

    // Bewertungen

    private fun ratings(stars: Int, note: String? = null) =
        RatingBook(mapOf("piste:1" to PisteRating.of(stars, listOf(PisteRating.Tag.VIEW), note, System.currentTimeMillis() / 1000.0)))

    @Test
    fun friendsSeeRatingsUntilTheyAreSwitchedOff() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg")
        val anna = live(server, "Anna")
        var book: RatingBook? = ratings(5, "Traumhaft")
        anna.ownRatings = { book }
        anna.join(greg.makeInvite())
        val id = anna.state.value.membership!!.memberID
        anna.syncRatings(); greg.syncRatings()
        assertEquals("Traumhaft", greg.state.value.friendRatings[id]?.ratings?.get("piste:1")?.note)
        assertTrue(anna.state.value.friendRatings.isEmpty())
        assertFalse("Traumhaft" in server.log || "piste:1" in server.log)
        book = null
        anna.syncRatings(); greg.syncRatings()
        assertTrue(greg.state.value.friendRatings.isEmpty())
    }

    /** Unverändertes geht nie doppelt hinaus, auch nicht nach einem Neustart; geholt wird nur, wenn sich etwas geändert hat. */
    @Test
    fun ratingsTravelOnlyWhenTheyChange() = runBlocking {
        val dir = java.nio.file.Files.createTempDirectory("crew").toFile()
        try {
            val server = MemoryCrewServer()
            val greg = live(server, "Greg")
            val file = File(dir, "crew-live.json")
            val anna = live(server, "Anna", file)
            val book = ratings(4)
            anna.ownRatings = { book }
            anna.join(greg.makeInvite())
            delay(200)
            anna.syncRatings(); anna.syncRatings()
            val again = live(server, "Anna", file)
            again.ownRatings = { book }
            again.syncRatings()
            assertEquals(1, server.ratingUploads)

            greg.isWatching = true
            greg.sync()
            delay(300)
            assertEquals(1, greg.state.value.friendRatings.size)
            val calls = server.ratingCalls
            greg.sync()
            delay(300)
            assertEquals(calls, server.ratingCalls)
            greg.isWatching = false
        } finally { dir.deleteRecursively() }
    }

    /** Ohne Netz bewertet: Der nächste Abgleich bringt es nach. Beim Verlassen der Crew verschwinden die der anderen. */
    @Test
    fun ratingsSurviveNoNetworkAndLeaveWithTheCrew() = runBlocking {
        val server = MemoryCrewServer()
        var clock = 1_797_940_800.0
        val greg = live(server, "Greg")
        val anna = live(server, "Anna", now = { clock })
        anna.join(greg.makeInvite())
        val book = ratings(3)
        anna.ownRatings = { book }
        server.dropAnswer = true
        anna.syncRatings()
        clock += 61
        anna.sync()
        delay(300)
        greg.syncRatings()
        assertEquals(1, greg.state.value.friendRatings.size)
        greg.leave()
        assertTrue(greg.state.value.friendRatings.isEmpty())
    }

    /** Der Server nimmt höchstens 32.000 Zeichen (`RATINGS_BLOB` in server/src/index.ts). */
    @Test
    fun longestRatingsFitTheServer() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg")
        greg.makeInvite()
        val big = RatingBook((0 until 400).associate {
            "piste:$it" to PisteRating.of(5, PisteRating.Tag.entries, "👨‍👩‍👧‍👦".repeat(100), 1_797_940_800.0 + it)
        })
        val shared = assertNotNull(big.shared(1_797_940_800.0))
        greg.ownRatings = { shared }
        greg.syncRatings()
        assertTrue(server.longestRatings in 20_001..32_000, "${server.longestRatings}")
        assertNotNull(shared.ratings["piste:399"])   // die neuesten bleiben
        Unit
    }

    @Test
    fun opensSharedTestVector() {
        val seal = CrewSeal(vector)
        assertEquals(CrewProfile("Zoë", "#7A5CFF"), seal.openProfile(profileBlob, vector.memberID))
        assertEquals(CrewPosition(1_797_940_800.0, 46.98123, 10.31456, 13.4, "run"), seal.openPosition(positionBlob, vector.memberID))
    }

    @Test
    fun sealIsBoundToMemberKindAndKey() {
        val seal = CrewSeal(vector)
        val p = CrewProfile("Greg", "#3A5BF0")
        val blob = seal.sealProfile(p, "a")
        assertEquals(p, seal.openProfile(blob, "a"))
        assertNull(seal.openProfile(blob, "b"))
        assertNull(seal.openPosition(blob, "a"))
        assertNull(CrewSeal(CrewMembership.founding()).openProfile(blob, "a"))
        assertNotEquals(blob, seal.sealProfile(p, "a"))
        assertNull(seal.openProfile("", "a"))
    }

    @Test
    fun inviteSurvivesLinkMessageAndScheme() {
        val m = CrewMembership.founding()
        val invite = CrewInvite(m.crewID, m.key, Base64Url.random(16))
        val link = invite.link("https://crew.example")
        assertEquals(invite, CrewInvite.parse(link))
        assertEquals(invite, CrewInvite.parse("Komm in meine Crew: $link\nBis morgen!"))
        assertEquals(invite, CrewInvite.parse("skitracker://join#" + link.substringAfter('#')))
        assertNull(CrewInvite.parse(link.dropLast(1)))
        assertNull(CrewInvite.parse(link + "x"))
        assertNull(CrewInvite.parse(""))
    }

    @Test
    fun sendsRarelyUnlessSomebodyWatches() {
        val p = CrewSyncPolicy()
        assertEquals(60.0, p.interval(watching = false, watched = false, inviting = false, failures = 0))
        assertEquals(15.0, p.interval(watching = false, watched = true, inviting = false, failures = 0))
        assertEquals(15.0, p.interval(watching = true, watched = false, inviting = false, failures = 0))
        assertEquals(300.0, p.interval(watching = false, watched = false, inviting = false, failures = 9))
        assertEquals(60.0, p.interval(watching = true, watched = false, inviting = false, failures = 9))
    }

    @Test
    fun statusShowsAgeWhenOld() {
        val m = CrewMember("a", "Anna", "#000000", position = spot.copy(speed = 10.0), updated = 1000.0)
        assertEquals("36 km/h", m.statusText(1020.0))
        assertEquals("im Lift", m.copy(position = spot.copy(activity = "lift")).statusText(1020.0))
        assertEquals("vor 6 min", m.statusText(1400.0))
        assertEquals("vor 3 h", m.statusText(1000.0 + 3 * 3600))
        assertEquals("kein Standort", m.statusText(1000.0 + 25 * 3600))
    }

    @Test fun friendsSeeEachOther() = runBlocking { friendsSeeEachOther(MemoryCrewServer()) }

    /** Derselbe Ablauf gegen den echten Server: `cd server && npm run dev`, dann `-PcrewServer=http://localhost:8787`. */
    @Test
    fun friendsSeeEachOtherOnRealServer() {
        val url = System.getProperty("crewServer")
        assumeTrue(url != null)
        runBlocking { friendsSeeEachOther(HttpCrewTransport(url)) }
    }

    private suspend fun friendsSeeEachOther(server: CrewTransport) {
        val greg = live(server, "Greg")
        val anna = live(server, "Anna")
        val invite = greg.makeInvite()
        anna.join(invite)
        anna.currentPosition = { spot }
        anna.sync()
        greg.sync()
        val seen = greg.state.value.friends.single()
        assertEquals("Anna", seen.name)
        assertEquals(spot, seen.position)
        assertTrue(greg.state.value.isOwner && !anna.state.value.isOwner)
        assertEquals("Greg", anna.state.value.friends.single().name)
        assertNull(anna.state.value.friends.single().position)
        // Einladung ist verbraucht
        assertEquals(CrewLive.Problem.INVITE_EXPIRED, assertFailsWith<CrewLive.Failure> { live(server, "Eve").join(invite) }.problem)
        // Unsichtbar löscht die Position
        anna.setHidden(true)
        delay(400)
        greg.sync()
        assertNull(greg.state.value.friends.single().position)
        // Entfernt: Die App vergisst die Crew
        greg.remove(seen)
        anna.sync()
        assertFalse(anna.state.value.isMember)
        assertNotNull(anna.state.value.notice)
        greg.leave()
        assertFalse(greg.state.value.isMember)
    }

    @Test
    fun serverSeesNeitherNamesNorCoordinates() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg").apply { currentPosition = { spot } }
        greg.makeInvite()
        greg.sync()
        for (secret in listOf("Greg", "46.98", greg.state.value.membership!!.key)) assertFalse(secret in server.log)
    }

    @Test
    fun lostAnswerDoesNotWasteTheInvite() = runBlocking {
        val server = MemoryCrewServer()
        val invite = live(server, "Greg").makeInvite()
        val anna = live(server, "Anna")
        server.dropAnswer = true
        assertEquals(CrewLive.Problem.OFFLINE, assertFailsWith<CrewLive.Failure> { anna.join(invite) }.problem)
        anna.join(invite)
        assertTrue(anna.state.value.isMember)
    }

    @Test
    fun unknownAnswersNeverEndTheMembership() = runBlocking {
        val server = MemoryCrewServer()
        val greg = live(server, "Greg")
        greg.makeInvite()
        server.fixed = CrewTransport.Reply(403, "<html>WLAN-Anmeldung</html>")
        greg.sync()
        greg.sync()
        assertTrue(greg.state.value.isMember && greg.state.value.isOffline)
        server.fixed = CrewTransport.Reply(200, "<html>WLAN-Anmeldung</html>")
        greg.sync()
        assertTrue(greg.state.value.isMember)
    }

    @Test
    fun ticksOnlyWhileRecordingOrWatching() = runBlocking {
        val server = MemoryCrewServer()
        var time = 1000.0
        val greg = live(server, "Greg") { time }
        greg.makeInvite()
        suspend fun syncs(): Int { val before = server.syncs; greg.tick(); delay(150); return server.syncs - before }
        assertEquals(0, syncs())
        greg.isRecording = { true }
        assertEquals(1, syncs())
        time += 30
        assertEquals(0, syncs())
        time += 31
        assertEquals(1, syncs())
    }

    @Test
    fun staysMemberAfterRestart() = runBlocking {
        val file = File.createTempFile("crew", ".json").also { it.delete() }
        try {
            val server = MemoryCrewServer()
            val greg = live(server, "Greg", file)
            greg.makeInvite()
            greg.setHidden(true)
            delay(150)
            val again = live(server, "Greg", file).state.value
            assertEquals(greg.state.value.membership, again.membership)
            assertTrue(again.isMember && again.isHidden)
        } finally {
            file.delete()
        }
    }
}

/** Verhält sich wie `server/src/crew.ts`, so weit die App es braucht. */
private class MemoryCrewServer : CrewTransport {
    private class Member(val id: String, val auth: String, var profile: String, var position: String? = null, var ratings: String? = null, var version: Long = 0)
    private val crews = HashMap<String, MutableList<Member>>()
    private val codes = HashSet<String>()
    var dropAnswer = false
    var fixed: CrewTransport.Reply? = null
    var log = ""
    var syncs = 0
    var ratingCalls = 0
    var ratingUploads = 0
    var longestRatings = 0

    override suspend fun send(method: String, path: String, authorization: String, body: String?): CrewTransport.Reply = synchronized(this) {
        log += path + body
        fixed?.let { return it }
        val reply = answer(method, path.split("/"), authorization, body)
        if (dropAnswer) { dropAnswer = false; throw IOException("timeout") }
        reply
    }

    private fun answer(method: String, parts: List<String>, auth: String, body: String?): CrewTransport.Reply {
        val input = body?.let { Json.parseToJsonElement(it).jsonObject } ?: emptyMap()
        val crew = parts[2]
        val id = auth.removePrefix("Bearer ").take(22)
        val profile = (input["profile"] as? JsonPrimitive)?.content
        val me = crews[crew]?.firstOrNull { it.auth == auth }
        val action = parts.getOrNull(3) ?: ""
        if (method == "PUT") { crews[crew] = mutableListOf(Member(id, auth, profile!!)); return CrewTransport.Reply(201, "{}") }
        if (action == "join") {
            if (me != null) return CrewTransport.Reply(200, "{}")
            if (!codes.remove(input["code"]!!.jsonPrimitive.content)) return CrewTransport.Reply(410, """{"error":"invite_expired"}""")
            crews[crew]!! += Member(id, auth, profile!!)
            return CrewTransport.Reply(200, "{}")
        }
        if (me == null) return CrewTransport.Reply(403, """{"error":"not_a_member"}""")
        return when (action) {
            "invites" -> Base64Url.random(16).let { codes += it; CrewTransport.Reply(201, """{"code":"$it","expiresIn":86400}""") }
            "members" -> { crews[crew]!!.removeAll { it.id == parts[4] }; CrewTransport.Reply(200, "{}") }
            "ratings" -> {
                ratingCalls++
                input["ratings"]?.let {
                    me.ratings = if (it is JsonNull) null else it.jsonPrimitive.content
                    me.version++
                    ratingUploads++
                    longestRatings = maxOf(longestRatings, me.ratings?.length ?: 0)
                }
                CrewTransport.Reply(200, buildJsonObject {
                    putJsonArray("members") {
                        for (m in crews[crew]!!) m.ratings?.let { r -> addJsonObject { put("id", m.id); put("ratings", r); put("version", m.version) } }
                    }
                }.toString())
            }
            else -> {
                syncs++
                if (profile != null) me.profile = profile
                input["position"]?.let { me.position = if (it is JsonNull) null else it.jsonPrimitive.content }
                CrewTransport.Reply(200, buildJsonObject {
                    put("watched", false)
                    putJsonArray("members") {
                        crews[crew]!!.forEachIndexed { i, m ->
                            addJsonObject {
                                put("id", m.id); put("owner", i == 0); put("profile", m.profile)
                                put("position", m.position); put("age", if (m.position == null) null else 0)
                                put("ratings", if (m.ratings == null) null else m.version)
                            }
                        }
                    }
                }.toString())
            }
        }
    }
}
