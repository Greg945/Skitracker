package com.greg.skitracker.core.power

import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.LocationConfiguration.Accuracy
import kotlinx.serialization.json.Json
import java.time.ZoneOffset
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Genauigkeitsprofile als [SensorPlan] (wie `SensorPlanTests.swift`). */
class SensorPlanTest {
    /** Wie `SettingsStore` in der App. */
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }

    @Test
    fun oldSettingsWithPreciseStillDecode() {
        val old = """{"profile":"precise","throttleInLift":true,"autoPause":false,"customAccuracy":"best","customDistanceFilter":7,"motionAnalysis":false}"""
        val s = json.decodeFromString(PowerSettings.serializer(), old)
        assertEquals(PowerProfile.PRECISE, s.profile)
        assertNull(s.customPlan)
        assertNull(s.maximumForDay)
        assertFalse(s.autoSave.isEnabled)
        val plan = s.plan(PowerProfile.PRECISE)
        assertEquals(SensorPlan.MotionLevel.MAXIMUM, plan.motion)
        assertFalse(plan.autoPause)
    }

    @Test
    fun unknownProfileFallsBackToBalanced() {
        assertEquals(PowerProfile.BALANCED, json.decodeFromString(PowerSettings.serializer(), """{"profile":"turbo"}""").profile)
    }

    @Test
    fun planRoundTrips() {
        for (profile in PowerProfile.entries) {
            val s = PowerSettings(
                profile = profile, customPlan = if (profile == PowerProfile.CUSTOM) SensorPlan.template(PowerProfile.TECHNIQUE) else null,
                maximumForDay = 1_778_307_200.0,
            )
            val back = json.decodeFromString(PowerSettings.serializer(), json.encodeToString(PowerSettings.serializer(), s))
            assertEquals(s, back)
            assertEquals(s.plan(profile), back.plan(profile))
        }
    }

    @Test
    fun keepForeverSurvivesEncoding() {
        val plan = SensorPlan.template(PowerProfile.PRECISE)
        assertNull(plan.keepRawDays)
        val noDefaults = Json { encodeDefaults = false }
        assertNull(noDefaults.decodeFromString(SensorPlan.serializer(), noDefaults.encodeToString(SensorPlan.serializer(), plan)).keepRawDays)
        assertNull(json.decodeFromString(SensorPlan.serializer(), json.encodeToString(SensorPlan.serializer(), plan)).keepRawDays)
        assertEquals(14, SensorPlan.template(PowerProfile.TECHNIQUE).keepRawDays)
    }

    @Test
    fun templatesMatchThePlan() {
        val s = PowerSettings()
        fun c(p: PowerProfile, st: PowerPolicy.State) = s.plan(p).configuration(st)
        assertEquals(LocationConfiguration.batterySaver, c(PowerProfile.BATTERY_SAVER, PowerPolicy.State.MOVING))
        assertEquals(LocationConfiguration(Accuracy.HUNDRED_METERS, 80.0), c(PowerProfile.BATTERY_SAVER, PowerPolicy.State.LIFT))
        assertEquals(LocationConfiguration(Accuracy.HUNDRED_METERS, 200.0), c(PowerProfile.BATTERY_SAVER, PowerPolicy.State.STATIONARY))
        assertEquals(LocationConfiguration.balanced, c(PowerProfile.BALANCED, PowerPolicy.State.MOVING))
        assertEquals(LocationConfiguration.idle, c(PowerProfile.BALANCED, PowerPolicy.State.LIFT))
        assertEquals(LocationConfiguration(Accuracy.BEST, 0.0), c(PowerProfile.TECHNIQUE, PowerPolicy.State.MOVING))
        assertEquals(LocationConfiguration.idle, c(PowerProfile.TECHNIQUE, PowerPolicy.State.LIFT))
        assertEquals(LocationConfiguration.precise, c(PowerProfile.PRECISE, PowerPolicy.State.MOVING))
        assertEquals(LocationConfiguration.precise, c(PowerProfile.PRECISE, PowerPolicy.State.LIFT))
        assertEquals(LocationConfiguration.idle, c(PowerProfile.PRECISE, PowerPolicy.State.STATIONARY))
        assertEquals(SensorPlan.MotionLevel.OFF, s.plan(PowerProfile.BATTERY_SAVER).motion)
        assertEquals(SensorPlan.MotionLevel.BASIC, s.plan(PowerProfile.BALANCED).motion)
        assertEquals(SensorPlan.MotionLevel.TECHNIQUE, s.plan(PowerProfile.TECHNIQUE).motion)
        assertEquals(SensorPlan.MotionLevel.MAXIMUM, s.plan(PowerProfile.PRECISE).motion)
        assertTrue(s.plan(PowerProfile.TECHNIQUE).fusionEnabled)
        assertFalse(s.plan(PowerProfile.BALANCED).fusionEnabled)
        assertEquals(100.0, SensorPlan.MotionLevel.MAXIMUM.sampleRate)
        assertTrue(SensorPlan.MotionLevel.TECHNIQUE.storesRaw && !SensorPlan.MotionLevel.BASIC.storesRaw)
    }

    @Test
    fun motionRunsOnlyWhereThePlanSays() {
        val balanced = SensorPlan.template(PowerProfile.BALANCED)
        assertTrue(balanced.motionActive(PowerPolicy.State.MOVING))
        assertFalse(balanced.motionActive(PowerPolicy.State.LIFT))
        val maximum = SensorPlan.template(PowerProfile.PRECISE)
        assertTrue(maximum.motionActive(PowerPolicy.State.LIFT) && maximum.motionActive(PowerPolicy.State.STATIONARY))
        assertFalse(SensorPlan.template(PowerProfile.BATTERY_SAVER).motionActive(PowerPolicy.State.MOVING))
    }

    @Test
    fun motionSwitchOnlyAffectsBalanced() {
        val s = PowerSettings(motionAnalysis = false)
        assertEquals(SensorPlan.MotionLevel.OFF, s.plan(PowerProfile.BALANCED).motion)
        assertEquals(SensorPlan.MotionLevel.TECHNIQUE, s.plan(PowerProfile.TECHNIQUE).motion)
    }

    @Test
    fun maximumForTodayEndsWithTheDay() {
        val morning = 1_767_600_000.0   // 2026-01-05 08:00 UTC
        val s = PowerSettings(profile = PowerProfile.BALANCED, maximumForDay = morning)
        assertEquals(PowerProfile.PRECISE, s.activeProfile(morning + 3600, ZoneOffset.UTC))
        assertEquals(SensorPlan.MotionLevel.MAXIMUM, s.plan(morning).motion)
        assertEquals(PowerProfile.BALANCED, s.activeProfile(morning + 2 * 86_400, ZoneOffset.UTC))
    }

    @Test
    fun customStartsFromLegacyFields() {
        var s = PowerSettings(profile = PowerProfile.CUSTOM, customAccuracy = Accuracy.TEN_METERS, customDistanceFilter = 8.0)
        assertEquals(LocationConfiguration(Accuracy.TEN_METERS, 8.0), s.plan().runGPS)
        s = s.copy(customPlan = SensorPlan.template(PowerProfile.PRECISE))
        assertEquals(SensorPlan.MotionLevel.MAXIMUM, s.plan().motion)
    }

    @Test
    fun fingerprintIsStable() {
        val a = SensorPlan.template(PowerProfile.TECHNIQUE)
        assertEquals(a.fingerprint, a.copy().fingerprint)
        assertNotEquals(a.fingerprint, a.copy(motion = SensorPlan.MotionLevel.MAXIMUM).fingerprint)
    }

    @Test
    fun rawSizeEstimate() {
        assertTrue(abs(SensorPlan.template(PowerProfile.PRECISE).rawMegabytesPerHour - 15.8) < 0.2)
        assertEquals(0.0, SensorPlan.template(PowerProfile.BALANCED).rawMegabytesPerHour)
    }

    /** Nach der Hütte ohne Barometer: Grobe Ortungen ohne Tempo wecken über den Ort, Zittern in der Hütte nicht (iOS 4.28). */
    @Test
    fun coarseFixesWithoutSpeedWakeFromAPause() {
        val policy = PowerPolicy(tuning = PowerPolicy.Tuning(vertical = com.greg.skitracker.core.tracking.VerticalTuning(usesBarometer = false)))
        val t0 = 1_800_000_000.0
        val hut = com.greg.skitracker.core.domain.GeoPoint(46.98, 10.32)
        fun fix(s: Double, meters: Double, accuracy: Double, speed: Double?) = com.greg.skitracker.core.sensors.SensorEvent.Location(
            com.greg.skitracker.core.sensors.LocationReading(t0 + s, com.greg.skitracker.core.geo.GeoMath.destination(hut, 90.0, meters),
                altitude = 2300.0, horizontalAccuracy = accuracy, verticalAccuracy = 8.0, speed = speed))
        for (s in 0..130) policy.process(fix(s.toDouble(), 0.0, 6.0, 0.0))
        kotlin.test.assertEquals(PowerPolicy.State.STATIONARY, policy.state)
        policy.process(fix(600.0, 70.0, 100.0, null))   // Zittern: näher als die gemeldete Genauigkeit
        kotlin.test.assertEquals(PowerPolicy.State.STATIONARY, policy.state)
        policy.process(fix(900.0, 120.0, 65.0, null))
        kotlin.test.assertEquals(PowerPolicy.State.MOVING, policy.state)
    }

    /** Gehtest vom 26.12.2026: Leichtes Bergauf galt als „Lift“, das gedrosselte GPS ließ je ~35 s Weg aus. Am Skitag spart es weiter. */
    @Test
    fun walkingTestNeverThrottlesTheGPSInALift() {
        fun climb(mode: com.greg.skitracker.core.tracking.TrackingMode, rate: Double): PowerPolicy {
            val tuning = mode.powerTuning.copy(vertical = com.greg.skitracker.core.tracking.VerticalTuning(usesBarometer = false))
            val policy = PowerPolicy(PowerSettings(profile = PowerProfile.TECHNIQUE), tuning)
            val base = com.greg.skitracker.core.domain.GeoPoint(46.98, 10.32)
            for (s in 0..150) policy.process(com.greg.skitracker.core.sensors.SensorEvent.Location(
                com.greg.skitracker.core.sensors.LocationReading(1_800_000_000.0 + s,
                    com.greg.skitracker.core.geo.GeoMath.destination(base, 90.0, 1.4 * s), altitude = 2000.0 + rate * s,
                    horizontalAccuracy = 4.0, verticalAccuracy = 3.0, speed = 1.4)))
            return policy
        }
        val walking = climb(com.greg.skitracker.core.tracking.TrackingMode.WALKING_TEST, 0.2)
        assertEquals(PowerPolicy.State.LIFT, walking.state)
        assertEquals(walking.plan.runGPS, walking.configuration)
        val skiing = climb(com.greg.skitracker.core.tracking.TrackingMode.SKI, 1.5)
        assertEquals(PowerPolicy.State.LIFT, skiing.state)
        assertEquals(skiing.plan.liftGPS, skiing.configuration)
    }
}
