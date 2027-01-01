package com.greg.skitracker.core.domain

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ResortWebcamTest {
    @Test fun bundledListIsUsable() {
        val file = ResortWebcam.parse(File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.webcams.json").readText())
        assertEquals(16, file.webcams.size)
        assertEquals(16, file.webcams.map { it.url }.toSet().size, "jede Kamera höchstens einmal")
        assertTrue(file.webcams.all { it.name.isNotBlank() && it.url.startsWith("https://www.ischgl.com/") })
        val heights = file.webcams.mapNotNull { it.elevation }
        assertEquals(heights.sortedDescending(), heights)
    }

    @Test fun dropsUnsafeLinks() {
        val text = """{"asOf":"","source":"","webcams":[{"name":"a","kind":"live","url":"http://a"},{"name":"b","kind":"webcam","url":"https://b"}]}"""
        assertEquals(listOf("b"), ResortWebcam.parse(text).webcams.map { it.name })
    }
}
