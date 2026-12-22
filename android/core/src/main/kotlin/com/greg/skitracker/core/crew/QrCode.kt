package com.greg.skitracker.core.crew

import kotlin.math.abs

/**
 * QR-Code für die Crew-Einladung (iOS nimmt CoreImage, Android hat nichts Eingebautes). Nur was dafür nötig ist:
 * Bytes, Fehlerkorrektur M, Versionen 1–10 (bis 213 Zeichen). Nach ISO/IEC 18004.
 */
class QrCode private constructor(private val version: Int, codewords: ByteArray) {
    val size = 17 + 4 * version
    private val dark = Array(size) { BooleanArray(size) }
    /** Feste Muster, die keine Daten tragen und nicht maskiert werden. */
    private val fixed = Array(size) { BooleanArray(size) }

    fun isDark(x: Int, y: Int) = y in 0 until size && x in 0 until size && dark[y][x]

    init {
        drawPatterns()
        drawData(codewords)
        val best = (0..7).minBy { mask(it); drawFormat(it); penalty().also { _ -> mask(it) } }
        mask(best)
        drawFormat(best)
    }

    private fun set(x: Int, y: Int, on: Boolean) { dark[y][x] = on; fixed[y][x] = true }

    private fun drawPatterns() {
        for (i in 0 until size) { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0) }
        for ((cx, cy) in listOf(3 to 3, size - 4 to 3, 3 to size - 4)) for (dy in -4..4) for (dx in -4..4) {
            val d = maxOf(abs(dx), abs(dy))
            if (cx + dx in 0 until size && cy + dy in 0 until size) set(cx + dx, cy + dy, d != 2 && d != 4)
        }
        val centers = if (version == 1) emptyList() else if (version < 7) listOf(6, size - 7) else listOf(6, 2 * version + 8, size - 7)
        for (cy in centers) for (cx in centers) {
            // In den drei Ecken sitzen schon die großen Muster
            if ((cx == 6 && cy == 6) || (cx == 6 && cy == size - 7) || (cx == size - 7 && cy == 6)) continue
            for (dy in -2..2) for (dx in -2..2) set(cx + dx, cy + dy, maxOf(abs(dx), abs(dy)) != 1)
        }
        drawFormat(0)   // Platz freihalten
        if (version >= 7) {
            val bits = version shl 12 or remainder(version, 0x1F25, 12)
            for (i in 0 until 18) {
                val on = bits shr i and 1 == 1
                set(size - 11 + i % 3, i / 3, on)
                set(i / 3, size - 11 + i % 3, on)
            }
        }
    }

    /** Maske und Fehlerkorrektur (M = 00), zweimal abgelegt. */
    private fun drawFormat(mask: Int) {
        val bits = (mask shl 10 or remainder(mask, 0x537, 10)) xor 0x5412
        fun on(i: Int) = bits shr i and 1 == 1
        for (i in 0..5) set(8, i, on(i))
        set(8, 7, on(6)); set(8, 8, on(7)); set(7, 8, on(8))
        for (i in 9..14) set(14 - i, 8, on(i))
        for (i in 0..7) set(size - 1 - i, 8, on(i))
        for (i in 8..14) set(8, size - 15 + i, on(i))
        set(8, size - 8, true)
    }

    /** Im Zickzack von rechts unten, immer zwei Spalten. */
    private fun drawData(codewords: ByteArray) {
        var i = 0
        var right = size - 1
        while (right >= 1) {
            if (right == 6) right = 5
            for (step in 0 until size) for (j in 0..1) {
                val x = right - j
                val y = if ((right + 1) and 2 == 0) size - 1 - step else step
                if (fixed[y][x] || i >= codewords.size * 8) continue
                dark[y][x] = codewords[i shr 3].toInt() shr (7 - (i and 7)) and 1 == 1
                i++
            }
            right -= 2
        }
    }

    private fun mask(m: Int) {
        for (y in 0 until size) for (x in 0 until size) if (!fixed[y][x]) {
            val invert = when (m) {
                0 -> (x + y) % 2
                1 -> y % 2
                2 -> x % 3
                3 -> (x + y) % 3
                4 -> (x / 3 + y / 2) % 2
                5 -> x * y % 2 + x * y % 3
                6 -> (x * y % 2 + x * y % 3) % 2
                else -> ((x + y) % 2 + x * y % 3) % 2
            } == 0
            if (invert) dark[y][x] = !dark[y][x]
        }
    }

    /** Wie schwer das Muster zu lesen ist: lange Streifen, Flächen, falsche Ecken, zu hell oder zu dunkel. */
    private fun penalty(): Int {
        var result = 0
        for (flip in listOf(false, true)) for (a in 0 until size) {
            fun at(b: Int) = if (flip) dark[b][a] else dark[a][b]
            var run = 0
            var history = 0
            for (b in 0 until size) {
                run = if (b > 0 && at(b) == at(b - 1)) run + 1 else 1
                if (run == 5) result += 3 else if (run > 5) result++
                history = (history shl 1 or (if (at(b)) 1 else 0)) and 0x7FF
                if (b >= 10 && (history == 0x05D || history == 0x5D0)) result += 40
            }
        }
        for (y in 1 until size) for (x in 1 until size) {
            if (dark[y][x] == dark[y - 1][x] && dark[y][x] == dark[y][x - 1] && dark[y][x] == dark[y - 1][x - 1]) result += 3
        }
        val count = dark.sumOf { row -> row.count { it } }
        return result + abs(count * 20 - size * size * 10) / (size * size) * 10
    }

    companion object {
        /** Je Version: Prüfbytes pro Block, dann die Datenbytes der Blöcke (Fehlerkorrektur M). */
        private val blocks = listOf(
            10 to listOf(16), 16 to listOf(28), 26 to listOf(44), 18 to listOf(32, 32), 24 to listOf(43, 43),
            16 to List(4) { 27 }, 18 to List(4) { 31 }, 22 to listOf(38, 38, 39, 39), 22 to listOf(36, 36, 36, 37, 37),
            26 to listOf(43, 43, 43, 43, 44),
        )

        fun encode(text: String): QrCode {
            val bytes = text.toByteArray()
            fun header(version: Int) = if (version < 10) 2 else 3
            val version = (1..10).firstOrNull { blocks[it - 1].second.sum() - header(it) >= bytes.size }
            requireNotNull(version) { "Text zu lang für den QR-Code" }
            val (ecc, sizes) = blocks[version - 1]
            // Kennung 0100 (Bytes), Länge, Text, Ende 0000: alles um ein halbes Byte versetzt
            val nibbles = ArrayList<Int>()
            nibbles += 4
            for (shift in (if (version < 10) 4 else 12) downTo 0 step 4) nibbles += bytes.size shr shift and 15
            for (b in bytes) { nibbles += b.toInt() shr 4 and 15; nibbles += b.toInt() and 15 }
            nibbles += 0
            val used = nibbles.size / 2
            val data = ByteArray(sizes.sum()) { i ->
                (if (i < used) nibbles[2 * i] shl 4 or nibbles[2 * i + 1] else if ((i - used) % 2 == 0) 0xEC else 0x11).toByte()
            }
            var start = 0
            val parts = sizes.map { n -> data.copyOfRange(start, start + n).also { start += n } }
            val checks = parts.map { errorCorrection(it, ecc) }
            val out = ArrayList<Byte>()
            for (i in 0 until sizes.max()) for (p in parts) if (i < p.size) out += p[i]
            for (i in 0 until ecc) for (c in checks) out += c[i]
            return QrCode(version, out.toByteArray())
        }

        /** Rest der Polynomdivision für Format- und Versionsangabe. */
        private fun remainder(value: Int, generator: Int, bits: Int): Int {
            var r = value
            repeat(bits) { r = r shl 1 xor (r shr (bits - 1)) * generator }
            return r
        }

        /** Reed-Solomon über GF(256) mit 0x11D. */
        private fun errorCorrection(data: ByteArray, degree: Int): ByteArray {
            val generator = IntArray(degree).also { it[degree - 1] = 1 }
            var root = 1
            repeat(degree) {
                for (j in 0 until degree) generator[j] = multiply(generator[j], root) xor (generator.getOrNull(j + 1) ?: 0)
                root = multiply(root, 2)
            }
            val rest = IntArray(degree)
            for (b in data) {
                val factor = (b.toInt() and 255) xor rest[0]
                rest.copyInto(rest, 0, 1)
                rest[degree - 1] = 0
                for (j in 0 until degree) rest[j] = rest[j] xor multiply(generator[j], factor)
            }
            return ByteArray(degree) { rest[it].toByte() }
        }

        private fun multiply(a: Int, b: Int): Int {
            var z = 0
            for (i in 7 downTo 0) z = (z shl 1 xor (z shr 7) * 0x11D) xor (b shr i and 1) * a
            return z
        }
    }
}
