package com.greg.skitracker.core.crew

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class QrCodeTest {
    private fun rows(text: String) = QrCode.encode(text).let { c -> (0 until c.size).map { y -> (0 until c.size).joinToString("") { x -> if (c.isDark(x, y)) "1" else "0" } } }

    /** Schreibt Codes aller Größen für die Prüfung mit einem fremden Leser (`-PqrDump=<Ordner>`). */
    @Test
    fun dumpsForExternalReader() {
        val dir = File(System.getProperty("qrDump") ?: return)
        for (n in listOf(1, 14, 15, 26, 42, 43, 62, 84, 106, 107, 122, 134, 152, 153, 180, 181, 213)) {
            val text = "https://crew.example/j#1.".padEnd(n, 'x').take(n - 1) + "é".take(0) + "Z"
            File(dir, "$n.txt").writeText(text + "\n" + rows(text).joinToString("\n"))
        }
    }

    @Test
    fun sizesFollowTheLength() {
        assertEquals(21, QrCode.encode("a".repeat(14)).size)
        assertEquals(25, QrCode.encode("a".repeat(15)).size)
        assertEquals(57, QrCode.encode("a".repeat(213)).size)
        assertFailsWith<IllegalArgumentException> { QrCode.encode("a".repeat(214)) }
    }
}
