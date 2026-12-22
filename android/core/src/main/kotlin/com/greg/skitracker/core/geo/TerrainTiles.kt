package com.greg.skitracker.core.geo

import java.io.ByteArrayInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.tan

/**
 * Geländehöhe aus der mitgelieferten `terrain.pmtiles` (Mapterhorn, Terrarium-kodierte WebP-Kacheln, bis Zoom 12),
 * wie `TerrainTiles.swift`. Liest PMTiles v3 selbst (Kopf, gzip-Verzeichnisse, Hilbert-Kachel-IDs).
 * Das Bild-Dekodieren (WebP → RGBA) kommt von außen ([decodeImage]), weil `:core` keine Android-Klassen kennt.
 */
class TerrainTiles(
    private val data: ByteArray,
    /** WebP/PNG → (Breite, Höhe, RGB je Pixel als 0xRRGGBB, zeilenweise von oben). */
    private val decodeImage: (ByteArray) -> Image?,
) : ElevationModel {
    class Image(val width: Int, val height: Int, val rgb: IntArray)

    private val zoom: Int
    private val rootOffset: Int
    private val rootLength: Int
    private val leafOffset: Int
    private val tileDataOffset: Int
    private val tiles = LinkedHashMap<Int, Grid?>()
    private val directories = HashMap<Int, List<Entry>>()

    private class Entry(var tileID: Long = 0, var offset: Long = 0, var length: Long = 0, var runLength: Long = 0)

    /** Dekodierte Kachel: Höhen zeilenweise von Nord nach Süd. */
    private class Grid(val size: Int, val heights: FloatArray)

    class NotPMTiles : Exception()

    init {
        if (data.size < 127 || String(data, 0, 7) != "PMTiles" || data[7].toInt() != 3) throw NotPMTiles()
        val b = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        rootOffset = b.getLong(8).toInt()
        rootLength = b.getLong(16).toInt()
        leafOffset = b.getLong(40).toInt()
        tileDataOffset = b.getLong(56).toInt()
        val internalCompression = data[97].toInt()
        val tileType = data[99].toInt()
        zoom = data[101].toInt()
        if (internalCompression !in 1..2 || (tileType != 4 && tileType != 2)) throw NotPMTiles()
    }

    override fun elevation(latitude: Double, longitude: Double): Double? = elevation(latitude, longitude, zoom)

    /**
     * Die Datei enthält je Zoomstufe alle Kacheln, die das Skigebiet berühren; die groben reichen
     * deshalb viel weiter (Zoom 9 ≈ 50 km, Zoom 7 ≈ 200 km Kantenlänge).
     */
    override fun coarseElevation(latitude: Double, longitude: Double): Double? {
        for (z in minOf(9, zoom) downTo minOf(7, zoom)) elevation(latitude, longitude, z)?.let { return it }
        return null
    }

    private fun elevation(latitude: Double, longitude: Double, zoom: Int): Double? {
        val n = (1 shl zoom).toDouble()
        val x = (longitude + 180) / 360 * n
        val latRad = latitude * PI / 180
        val y = (1 - ln(tan(latRad) + 1 / cos(latRad)) / PI) / 2 * n
        val tx = floor(x).toInt()
        val ty = floor(y).toInt()
        if (tx < 0 || ty < 0 || tx >= n || ty >= n) return null
        val grid = grid(zoom, tx, ty) ?: return null
        val px = (x - tx) * grid.size - 0.5
        val py = (y - ty) * grid.size - 0.5
        val x0 = min(max(floor(px).toInt(), 0), grid.size - 2)
        val y0 = min(max(floor(py).toInt(), 0), grid.size - 2)
        val fx = min(max(px - x0, 0.0), 1.0)
        val fy = min(max(py - y0, 0.0), 1.0)
        fun h(i: Int, j: Int) = grid.heights[j * grid.size + i].toDouble()
        val top = h(x0, y0) * (1 - fx) + h(x0 + 1, y0) * fx
        val bottom = h(x0, y0 + 1) * (1 - fx) + h(x0 + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy
    }

    // Kacheln

    @Synchronized
    private fun grid(z: Int, x: Int, y: Int): Grid? {
        val id = tileID(z, x, y)
        if (tiles.containsKey(id)) return tiles[id]
        val decoded = findTile(id.toLong())?.let { (o, l) ->
            val start = tileDataOffset + o.toInt()
            decode(data.copyOfRange(start, start + l.toInt()))
        }
        if (tiles.size > 32) tiles.clear()
        tiles[id] = decoded
        return decoded
    }

    private fun findTile(id: Long): Pair<Long, Long>? {
        var dirOffset = rootOffset
        var dirLength = rootLength
        repeat(4) {
            val entries = directory(dirOffset, dirLength)
            val i = lastIndex(entries, id) ?: return null
            val e = entries[i]
            if (e.runLength > 0) return if (id < e.tileID + e.runLength) e.offset to e.length else null
            dirOffset = leafOffset + e.offset.toInt()
            dirLength = e.length.toInt()
        }
        return null
    }

    private fun lastIndex(entries: List<Entry>, id: Long): Int? {
        var lo = 0
        var hi = entries.size - 1
        var found: Int? = null
        while (lo <= hi) {
            val mid = (lo + hi) / 2
            if (entries[mid].tileID <= id) { found = mid; lo = mid + 1 } else hi = mid - 1
        }
        return found
    }

    private fun directory(offset: Int, length: Int): List<Entry> {
        directories[offset]?.let { return it }
        val raw = data.copyOfRange(offset, offset + length)
        val bytes = gunzip(raw) ?: raw
        var o = 0
        fun varint(): Long {
            var v = 0L
            var shift = 0
            while (o < bytes.size) {
                val b = bytes[o].toInt() and 0xFF
                o++
                v = v or ((b and 0x7f).toLong() shl shift)
                if (b and 0x80 == 0) break
                shift += 7
            }
            return v
        }
        val n = varint().toInt()
        val entries = List(n) { Entry() }
        var last = 0L
        for (i in 0 until n) { last += varint(); entries[i].tileID = last }
        for (i in 0 until n) entries[i].runLength = varint()
        for (i in 0 until n) entries[i].length = varint()
        for (i in 0 until n) {
            val v = varint()
            entries[i].offset = if (v == 0L && i > 0) entries[i - 1].offset + entries[i - 1].length else v - 1
        }
        directories[offset] = entries
        return entries
    }

    /** Terrarium: Höhe = R·256 + G + B/256 − 32768. */
    private fun decode(tile: ByteArray): Grid? {
        val img = decodeImage(tile) ?: return null
        if (img.width != img.height || img.width <= 1) return null
        val heights = FloatArray(img.width * img.height) { i ->
            val c = img.rgb[i]
            ((c shr 16) and 0xFF) * 256f + ((c shr 8) and 0xFF) + (c and 0xFF) / 256f - 32768f
        }
        return Grid(img.width, heights)
    }

    companion object {
        fun load(file: File, decodeImage: (ByteArray) -> Image?): TerrainTiles? =
            runCatching { TerrainTiles(file.readBytes(), decodeImage) }.getOrNull()

        /** PMTiles-Kachel-ID: Kacheln aller kleineren Zoomstufen plus Hilbert-Index. */
        fun tileID(z: Int, x: Int, y: Int): Int {
            var acc = 0
            for (i in 0 until z) acc += 1 shl (2 * i)
            val n = 1 shl z
            var d = 0
            var xx = x
            var yy = y
            var s = n / 2
            while (s > 0) {
                val rx = if (xx and s > 0) 1 else 0
                val ry = if (yy and s > 0) 1 else 0
                d += s * s * ((3 * rx) xor ry)
                if (ry == 0) {
                    if (rx == 1) { xx = s - 1 - xx; yy = s - 1 - yy }
                    val t = xx; xx = yy; yy = t
                }
                s /= 2
            }
            return acc + d
        }

        fun gunzip(d: ByteArray): ByteArray? {
            if (d.size < 18 || d[0] != 0x1f.toByte() || d[1] != 0x8b.toByte()) return null
            return runCatching { GZIPInputStream(ByteArrayInputStream(d)).use { it.readBytes() } }.getOrNull()
        }
    }
}
