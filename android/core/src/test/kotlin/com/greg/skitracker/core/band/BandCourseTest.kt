package com.greg.skitracker.core.band

import com.greg.skitracker.core.learn.SnowboardCourse
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runTest
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class)
class BandCourseTest {
    /** Nachgebautes Band mit Gadgetbridge IMU, Verhalten nach Abschnitt 8 der Anbindungs-Doku. */
    private class FakeBand(private val scope: CoroutineScope, var capacity: Int = 5, vararg extra: BandFace) {
        var faces = listOf(BandFace("f1", "Werk 1", factory = true), BandFace("f2", "Werk 2", factory = true), BandFace("k", "ski-kombi", active = true)) + extra
        val done = mutableListOf<String>()
        var course: BandCourse? = null
        var saved = BandCourse.Saved()
        var online = true
        var answersInstall = true
        var unshared = 0
        private var next = 100
        val names get() = faces.filter { !it.factory }.map { it.name }.toSet()
        val active get() = faces.first { it.active }.name
        val ops get() = done.filter { it != "list" }

        fun build(from: BandCourse.Saved = saved) = BandCourse(from, { saved = it }, ::receive, { "content://$it" }, { unshared++ }).also { course = it }

        private fun reply(event: String, value: String) = course!!.onEvent(event, value)
        private fun activate(id: String) { faces = faces.map { it.copy(active = it.id == id) } }

        fun receive(extras: Map<String, Any>) {
            if (!online) return
            val command = extras["watchface"] as? String ?: return
            scope.launch {
                delay(200)
                val id = extras["id"] as String?
                val face = faces.firstOrNull { it.id == id }
                when (command) {
                    "list" -> { done += "list"; reply("watchface_list", faces.joinToString(",", "[", "]") { """{"id":"${it.id}","name":"${it.name}","active":${it.active},"factory":${it.factory}}""" }) }
                    "activate" -> if (face == null) reply("watchface_error", "unknown_id") else { done += "show ${face.name}"; activate(face.id); reply("watchface_activated", face.id) }
                    "delete" -> when {
                        face == null -> reply("watchface_error", "unknown_id")
                        face.factory -> reply("watchface_error", "is_factory")
                        face.active -> reply("watchface_error", "is_active")
                        else -> { done += "delete ${face.name}"; faces = faces - face; reply("watchface_deleted", face.id) }
                    }
                    "install" -> {
                        if (faces.size >= capacity) { reply("watchface_error", "too_many"); return@launch }
                        val name = (extras["uri"] as String).removePrefix("content://")
                        assertTrue(course!!.transferring)
                        repeat(4) { delay(25_000); reply("watchface_progress", "${it * 25}") }   // länger als die Wartegrenze ohne Fortschritt
                        val new = BandFace("${next++}", name)
                        done += "install $name"
                        faces = faces + new
                        activate(new.id)
                        if (answersInstall) reply("watchface_installed", new.id)
                    }
                }
            }
        }
    }

    private fun drill(id: String) = SnowboardCourse.drill(id)!!

    private fun TestScope.start(band: FakeBand, first: String): Pair<BandCourse, Job> {
        val course = band.build()
        course.select(drill(first))
        course.turn(true)
        return course to backgroundScope.launch { course.run() }
    }

    private fun TestScope.settle() = advanceTimeBy(600_000)

    @Test
    fun everyDrillHasItsFiles() {
        assertEquals(SnowboardCourse.drills.map { it.id }, CourseFaces.parts.keys.toList())
        for (d in SnowboardCourse.drills) if (d.variants.isNotEmpty()) assertEquals(d.variants.map { it.title }, CourseFaces.of(d).map { it.title }, d.id)
        val files = File("../app/src/main/assets/band").listFiles()!!.map { it.nameWithoutExtension }.toSet()
        assertEquals(files, CourseFaces.files)
        assertEquals(70, files.size)
    }

    @Test
    fun singleDrillPreloadsTheNextAndSwapsOnSelection() = runTest {
        val band = FakeBand(backgroundScope)
        val (course) = start(band, "edge-feel")
        settle()
        assertEquals(listOf("install 03-Kanten", "install 04-Gleiten", "show 03-Kanten"), band.ops)
        assertEquals(BandCourse.Phase.READY, course.state.value.phase)
        band.done.clear()
        course.input(CourseInput.NEXT)
        settle()
        // Die vorgeladene ist sofort da, dann geht die alte und die übernächste kommt
        assertEquals(listOf("show 04-Gleiten", "delete 03-Kanten", "install 05-Fersen-rutschen", "show 04-Gleiten"), band.ops)
        assertEquals(setOf("ski-kombi", "04-Gleiten", "05-Fersen-rutschen"), band.names)
        assertEquals(4, band.unshared + 1)
    }

    @Test
    fun bothPartsAreDeletedBeforeTheNextDrill() = runTest {
        val band = FakeBand(backgroundScope)
        val (course) = start(band, "quick-stop")
        settle()
        assertEquals(setOf("ski-kombi", "15-Stopp-Fersen", "15-Stopp-Zehen"), band.names)
        assertEquals("15-Stopp-Fersen", band.active)
        band.done.clear()
        course.input(CourseInput.PART)
        settle()
        assertEquals(listOf("show 15-Stopp-Zehen"), band.ops)
        band.done.clear()
        course.input(CourseInput.NEXT)
        settle()
        assertEquals(listOf("show ski-kombi", "delete 15-Stopp-Fersen", "delete 15-Stopp-Zehen", "install 16-Ziehweg", "install 17-Steil-Zehen", "show 16-Ziehweg"), band.ops)
    }

    @Test
    fun replacingWithAFreeSlotInstallsFirst() {
        val faces = listOf(BandFace("f1", "", factory = true), BandFace("f2", "", factory = true), BandFace("k", "ski-kombi"), BandFace("a", "", active = true))
        val step = FacePlanner.next(faces, mapOf("a" to "03-Kanten"), "05-Fersen-rutschen", listOf("05-Fersen-rutschen", "06-Zehen-rutschen"), faces[2])
        assertEquals(FacePlanner.Step.Install("05-Fersen-rutschen"), step)
    }

    @Test
    fun changingTheFrontFootSwapsTheAnimations() = runTest {
        val band = FakeBand(backgroundScope)
        val (course) = start(band, "quick-stop")
        settle()
        course.input(CourseInput.PART)
        settle(); band.done.clear()
        course.setGoofy(true)
        settle()
        assertEquals("G15Stopp-Zehen", band.active)   // Übung und Teil bleiben
        assertEquals(setOf("ski-kombi", "G15Stopp-Fersen", "G15Stopp-Zehen"), band.names)
        assertEquals(BandCourse.Phase.READY, course.state.value.phase)
    }

    @Test
    fun quickSteppingLoadsOnlyTheLastDrill() = runTest {
        val band = FakeBand(backgroundScope)
        val (course) = start(band, "edge-feel")
        settle(); band.done.clear()
        repeat(4) { course.input(CourseInput.NEXT); advanceTimeBy(700) }
        assertEquals("traverse", course.state.value.drill.id)
        settle()
        assertEquals(listOf("07-Schraeg-Fersen", "07-Schraeg-Zehen"), band.ops.filter { it.startsWith("install") }.map { it.removePrefix("install ") })
    }

    @Test
    fun foreignFacesAreOnlyDeletedAfterApproval() = runTest {
        val band = FakeBand(backgroundScope, 5, BandFace("x", "Mein Foto"), BandFace("y", "01-Rollern"))
        val (course) = start(band, "skating")
        settle()
        assertTrue(band.ops.none { it.startsWith("delete") || it.startsWith("install") })
        assertEquals(BandCourse.Phase.PROBLEM, course.state.value.phase)
        // Auch eins mit unserem Namen gilt als fremd, solange die App es nicht selbst installiert hat; ski-kombi steht nie zur Wahl
        assertEquals(listOf("x", "y"), course.state.value.inTheWay.map { it.id })
        course.approveDeletion("x")
        settle()
        assertEquals(setOf("ski-kombi", "01-Rollern"), band.names)
        assertEquals(1, band.ops.count { it.startsWith("delete") })
        assertEquals(BandCourse.Phase.READY, course.state.value.phase)
        assertEquals(listOf("y"), course.state.value.inTheWay.map { it.id })   // zweiter Platz fehlt noch
    }

    @Test
    fun homeIsNeverDeletedEvenWhenApproved() {
        val faces = listOf(BandFace("k", "ski-kombi", active = true), BandFace("f", "", factory = true))
        val step = FacePlanner.next(faces, emptyMap(), "01-Rollern", listOf("01-Rollern"), faces[0], approved = setOf("k", "f"))
        assertEquals(FacePlanner.Step.Install("01-Rollern"), step)
    }

    @Test
    fun smallerBandWorksWithOneAnimation() = runTest {
        val band = FakeBand(backgroundScope, 4)
        val (course) = start(band, "edge-feel")
        settle()
        assertEquals("03-Kanten", band.active)
        assertEquals(BandCourse.Phase.READY, course.state.value.phase)
        course.input(CourseInput.NEXT)
        settle()
        assertEquals("04-Gleiten", band.active)
        assertEquals(setOf("ski-kombi", "04-Gleiten"), band.names)
    }

    @Test
    fun lostAnswerIsRecognizedLaterInsteadOfInstallingTwice() = runTest {
        val band = FakeBand(backgroundScope)
        band.answersInstall = false
        start(band, "edge-feel")
        settle(); settle()
        assertEquals(1, band.ops.count { it == "install 03-Kanten" })
        assertEquals(setOf("03-Kanten", "04-Gleiten"), band.saved.own.values.toSet())
    }

    @Test
    fun survivesARestartWithoutReinstalling() = runTest {
        val band = FakeBand(backgroundScope)
        val (_, job) = start(band, "edge-feel")
        settle(); job.cancel(); band.done.clear()
        val again = band.build()
        assertEquals("edge-feel", again.state.value.drill.id)
        again.turn(true)
        backgroundScope.launch { again.run() }
        settle()
        assertEquals(emptyList(), band.ops)
        assertEquals(BandCourse.Phase.READY, again.state.value.phase)
    }

    @Test
    fun turningOffDuringATransferEndsOnTheNormalFace() = runTest {
        val band = FakeBand(backgroundScope)
        val (course, job) = start(band, "edge-feel")
        advanceTimeBy(20_000)
        assertTrue(course.transferring)
        course.turn(false)
        settle()
        assertTrue(job.isCompleted)
        assertFalse(course.transferring)
        assertEquals("ski-kombi", band.active)
        assertNull(course.page())
    }

    @Test
    fun unreachableBandIsReportedAndRetried() = runTest {
        val band = FakeBand(backgroundScope)
        band.online = false
        val (course) = start(band, "ollie")
        advanceTimeBy(200_000)
        assertEquals(BandCourse.Phase.PROBLEM, course.state.value.phase)
        assertNotNull(course.state.value.problem)
        band.online = true
        settle()
        assertEquals("21-Ollie", band.active)
        band.online = false
        course.turn(false)
        settle()
        assertEquals(BandCourse.Phase.OFF, course.state.value.phase)
    }

    @Test
    fun volumeKeysStepThroughTheCourse() {
        val remote = CourseRemote()
        assertNull(remote.input("volume", "50"))   // ohne Vergleich keine Richtung
        remote.music(CoursePage("a", "b", 14))
        assertEquals(CourseInput.NEXT, remote.input("volume", "20"))
        assertEquals(CourseInput.NEXT, remote.input("volume", "26"))
        assertEquals(CourseInput.PREVIOUS, remote.input("volume", "20"))
        assertEquals(CourseInput.PART, remote.input("button", "pause"))
        assertNull(remote.input("button", "next"))
        assertEquals(CourseInput.NEXT, remote.input("button", "next", alone = true))
    }

    @Test
    fun courseIsTheFirstPageDuringASkiDay() {
        val d = BandDisplay()
        val v = BandValues(BandValues.Activity.PAUSE, place = "Piste 11", topSpeed = 10.0)
        fun title(m: Map<String, Any>?) = m?.get("title")
        assertEquals("Piste 11", title(d.tick(v).last()))
        assertNull(d.courseInput("volume", "50"))
        val on = v.copy(course = CoursePage("1/22 Rollern", "x", 10))
        assertEquals("1/22 Rollern", title(d.tick(on).last()))
        assertEquals(CourseInput.NEXT, d.courseInput("volume", "16"))
        assertEquals("2/22 Fallen", title(d.course(CoursePage("2/22 Fallen", "x", 14))))
        assertEquals("Piste 11", title(d.button("next")))
        assertNull(d.courseInput("volume", "90"))   // auf den anderen Seiten bleibt Lauter ohne Funktion
        assertEquals("2/22 Fallen", title(d.button("play")))
        assertEquals("Piste 11", title(d.tick(v).last()))
    }
}
