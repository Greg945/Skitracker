package com.greg.skitracker.core.learn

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
        if (s.engaged != RiderState.Edge.FLAT) {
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
        assertEquals(0.0, listOf(1, -1).minOf { p.onBoard(0.0, it * RiderPose.BOARD_WIDTH / 2).z }, 0.001)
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
