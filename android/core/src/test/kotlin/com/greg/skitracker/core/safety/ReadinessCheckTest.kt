package com.greg.skitracker.core.safety

import com.greg.skitracker.core.safety.ReadinessCheck.Input
import com.greg.skitracker.core.safety.ReadinessCheck.Level
import com.greg.skitracker.core.safety.ReadinessCheck.Topic
import kotlin.test.Test
import kotlin.test.assertEquals

class ReadinessCheckTest {
    private fun level(topic: Topic, input: Input) = ReadinessCheck(input).items.first { it.topic == topic }.level

    @Test
    fun everythingFineIsReady() {
        val check = ReadinessCheck(Input())
        assertEquals(Level.GOOD, check.worst)
        assertEquals(Topic.entries.toList(), check.items.map { it.topic })
    }

    @Test
    fun whatStopsTheRecordingIsAProblem() {
        assertEquals(Level.PROBLEM, level(Topic.LOCATION, Input(location = ReadinessCheck.Location.DENIED)))
        assertEquals(Level.PROBLEM, level(Topic.LOCATION, Input(preciseLocation = false)))
        assertEquals(Level.PROBLEM, level(Topic.MODE, Input(replayMode = true)))
        assertEquals(Level.PROBLEM, level(Topic.MODE, Input(walkingTest = true)))
        assertEquals(Level.PROBLEM, level(Topic.STORAGE, Input(freeSpace = 50_000_000)))
        assertEquals(Level.PROBLEM, level(Topic.MAP, Input(hasMap = false)))
    }

    @Test
    fun theRestIsOnlyAHint() {
        assertEquals(Level.HINT, level(Topic.RESTART, Input(location = ReadinessCheck.Location.WHEN_IN_USE)))
        assertEquals(Level.HINT, level(Topic.STORAGE, Input(freeSpace = 200_000_000)))
        assertEquals(Level.HINT, level(Topic.BATTERY, Input(battery = 0.5)))
        assertEquals(Level.GOOD, level(Topic.BATTERY, Input(battery = 0.5, isCharging = true)))
        assertEquals(Level.HINT, level(Topic.OPTIMIZATION, Input(batteryOptimized = true)))
        assertEquals(Level.HINT, level(Topic.NOTIFICATIONS, Input(notifications = false)))
    }

    @Test
    fun problemsComeFirst() {
        val items = ReadinessCheck(Input(needsExport = true, hasMap = false)).items
        assertEquals(listOf(Topic.MAP, Topic.BACKUP), items.take(2).map { it.topic })
    }
}
