package com.greg.skitracker.core.learn

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SnowboardCourseTest {
    private fun eachFrame(check: (Drill, Double, RiderState) -> Unit) {
        for (drill in SnowboardCourse.drills) for (motion in drill.motions) {
            var t = 0.0
            while (t <= motion.duration) { check(drill, t, motion.state(t)); t += 0.05 }
        }
    }

    @Test
    fun drillsAreComplete() {
        val drills = SnowboardCourse.drills
        assertEquals(drills.size, drills.map { it.id }.toSet().size)
        for (d in drills) {
            assertTrue(d.steps.size >= 3 && d.mistakes.isNotEmpty(), d.id)
            assertTrue(d.video?.isValid ?: true, d.id)
            assertEquals(d.motion, d.motions.first(), d.id)
            for (m in d.motions) {
                assertEquals(0.0, m.captions.first().first, d.id)
                assertTrue(m.captions.zipWithNext().all { (a, b) -> a.first < b.first } && m.captions.last().first < m.duration, d.id)
            }
        }
    }

    /** Belastet ist die Kante auf der Bergseite: sonst zeigt die Animation einen Sturz als richtige Technik. */
    @Test
    fun loadedEdgeIsNeverOnTheDownhillSide() = eachFrame { drill, t, s ->
        // Beim Carven fährt das Board genau in Richtung der Nose: Es kann nicht verkanten und darf früh auf die neue Kante.
        val carved = abs(s.yaw - s.heading) < 0.5 && s.speed > 3
        if (s.engaged != RiderState.Edge.FLAT && !carved) {
            val toe = RiderPose.of(s).let { Vec3(-it.along.y, it.along.x, 0.0) }
            val side = if (s.engaged == RiderState.Edge.TOE) toe else toe * -1.0
            assertTrue(side.y <= 0.05, "${drill.id} at $t: loaded edge points downhill (${side.y})")
        }
    }

    /** Das Board rutscht nie zur belasteten Kante hin (Verkanten). */
    @Test
    fun boardNeverSlidesOntoTheLoadedEdge() = eachFrame { drill, t, s ->
        if (s.engaged != RiderState.Edge.FLAT && s.speed > 0.05) {
            val drift = sin(Math.toRadians(s.yaw - s.heading)) * if (s.engaged == RiderState.Edge.TOE) 1 else -1
            assertTrue(drift <= 0.03, "${drill.id} at $t: catches the edge ($drift, yaw ${s.yaw}, heading ${s.heading})")
        }
    }

    @Test
    fun bodyHoldsTogether() = eachFrame { drill, t, s ->
        val p = RiderPose.of(s)
        for ((a, k, h) in listOf(Triple(p.frontAnkle, p.frontKnee, p.frontHip), Triple(p.backAnkle, p.backKnee, p.backHip))) {
            assertEquals(RiderPose.BONE, (k - a).length, 0.01, "${drill.id} shin at $t")
            assertEquals(RiderPose.BONE, (h - k).length, 0.05, "${drill.id} thigh at $t")
        }
        val joints = listOf(p.hips, p.chest, p.head, p.frontKnee, p.backKnee, p.frontHand, p.backHand, p.frontAnkle, p.backAnkle)
        assertTrue(joints.all { it.z >= 0.02 }, "${drill.id} at $t: below the snow")
        // Tiefster Punkt des Boards liegt auf dem Schnee.
        val lowest = listOf(1, -1).minOf { a -> listOf(1, -1).minOf { side -> p.onBoard(a * RiderPose.CONTACT, side * RiderPose.BOARD_WIDTH / 2).z } }
        assertEquals(s.lift, lowest, 0.001, "${drill.id} at $t")
    }

    /** Beim Sturz berührt der Körper den Schnee: Po beim Sitzen, Rücken beim Abrollen, Knie und Unterarme nach vorne. */
    @Test
    fun fallsReachTheSnow() {
        val (backward, forward) = SnowboardCourse.drill("falling")!!.motions
        val lying = backward.state(2.9)
        assertEquals(RiderState.Support.BACK, lying.support)
        RiderPose.of(lying).let { assertTrue(it.hips.z < 0.17 && it.chest.z < 0.22, "back is in the air") }
        assertEquals(RiderState.Support.SEAT, backward.state(5.0).support)
        val down = forward.state(2.8)
        assertEquals(RiderState.Support.KNEES, down.support)
        RiderPose.of(down).let { p -> assertTrue(listOf(p.frontKnee, p.backKnee, p.frontElbow, p.backElbow, p.frontHand, p.backHand).all { it.z < 0.12 }, "knees or arms in the air: $p") }
        for (m in listOf(backward, forward)) assertEquals(RiderState.Support.FEET, m.state(m.duration).support)
    }

    /** Das rote Schild an der Kante darf dem Satz nicht widersprechen: Gelöst wird nur, wenn der Satz es sagt. */
    @Test
    fun edgeIsHeldWhileTheCaptionSaysSo() {
        for (drill in SnowboardCourse.drills) for (m in drill.motions) {
            var t = 0.0
            while (t < m.duration) {
                val s = m.state(t)
                val releases = s.edge * m.edgeChange(t) < 0 && abs(m.edgeChange(t)) >= 14 && s.engaged != RiderState.Edge.FLAT
                if (releases) assertTrue(listOf("zu Ende", "Ganz tief", "quer:", "ausfahren", "halten,").none { it in m.caption(t + 0.06) }, "${drill.id} at $t: ${m.caption(t)}")
                t += 0.05
            }
        }
    }

    /** Beide Fassungen zeigen verschiedene Kanten, Switch fährt mit dem Tail voraus. */
    @Test
    fun variantsShowTheOtherEdge() {
        val (heels, toes) = SnowboardCourse.drill("traverse")!!.motions
        assertEquals(RiderState.Edge.HEEL, heels.state(3.0).engaged)
        assertEquals(RiderState.Edge.TOE, toes.state(3.0).engaged)
        val s = SnowboardCourse.drill("switch")!!.motion.state(1.9)
        assertTrue(cos(Math.toRadians(s.yaw - s.heading)) < -0.9)
    }

    @Test
    fun trackIsSmoothAndClamped() {
        val track = Track(1.0 to 0.0, 2.0 to 10.0)
        assertEquals(0.0, track.at(0.0)); assertEquals(5.0, track.at(1.5), 1e-9); assertEquals(10.0, track.at(9.0))
    }

    @Test
    fun nextDrillFollowsTheOrder() {
        val ids = SnowboardCourse.drills.map { it.id }
        assertEquals(ids.first(), SnowboardCourse.next(emptySet())?.id)
        assertEquals(ids[1], SnowboardCourse.next(setOf(ids[0], ids[3]))?.id)
        assertNull(SnowboardCourse.next(ids.toSet()))
    }
}
