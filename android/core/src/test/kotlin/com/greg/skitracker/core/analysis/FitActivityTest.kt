package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.tracking.TrackPoint
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.floor
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FitActivityTest {
    private companion object {
        val track: List<TrackPoint> = Fixtures.track("ischgl_technique_demo.skireplay").second.distinctBy { floor(it.timestamp) }
    }

    private fun activity(points: List<TrackPoint> = track, sport: FitActivity.Sport = FitActivity.Sport.SKI) =
        FitActivity(points, sport, distance = 5432.1, ascent = 410.0, descent = 402.0, maxSpeed = 17.5)

    /** Kleiner Leser nur für den Test: Nachrichtennummer und Werte je Feld. */
    private fun messages(b: ByteArray): List<Pair<Int, Map<Int, Long>>> {
        fun u(at: Int) = b[at].toLong() and 0xFF
        fun int(at: Int, size: Int) = (0 until size).fold(0L) { sum, k -> sum or (u(at + k) shl (8 * k)) }
        val out = mutableListOf<Pair<Int, Map<Int, Long>>>()
        val definitions = HashMap<Int, Pair<Int, List<Triple<Int, Int, Int>>>>()
        var i = u(0).toInt()
        while (i < b.size - 2) {
            val header = u(i++).toInt()
            val local = header and 0x0F
            if (header and 0x40 != 0) {
                val count = u(i + 4).toInt()
                definitions[local] = int(i + 2, 2).toInt() to
                    (0 until count).map { Triple(u(i + 5 + it * 3).toInt(), u(i + 6 + it * 3).toInt(), u(i + 7 + it * 3).toInt()) }
                i += 5 + count * 3
            } else {
                val (number, fields) = definitions.getValue(local)
                out += number to fields.associate { (field, size, type) ->
                    val raw = int(i, size)
                    i += size
                    field to if (type == 0x85) raw.toInt().toLong() else raw
                }
            }
        }
        return out
    }

    @Test
    fun headerAndChecksumsAreValid() {
        val bytes = assertNotNull(activity().data())
        assertEquals(14, bytes[0].toInt())
        assertEquals(".FIT", String(bytes.copyOfRange(8, 12), Charsets.US_ASCII))
        assertEquals(bytes.size - 16, (4..7).fold(0) { sum, k -> sum or ((bytes[k].toInt() and 0xFF) shl (8 * (k - 4))) })
        // Eine Prüfsumme über Daten samt ihrer Prüfsumme ergibt 0.
        assertEquals(0, FitActivity.crc(bytes.copyOfRange(0, 14)))
        assertEquals(0, FitActivity.crc(bytes))
    }

    @Test
    fun sessionCarriesSportAndNumbersOfTheDay() {
        for ((sport, value) in listOf(FitActivity.Sport.SKI to 13L, FitActivity.Sport.SNOWBOARD to 14L)) {
            val all = messages(assertNotNull(activity(sport = sport).data()))
            assertEquals(0, all.first().first)
            assertEquals(34, all.last().first)
            val session = all.first { it.first == 18 }.second
            assertEquals(value, session[5])
            assertEquals(543_210L, session[9])
            assertEquals(410L, session[22])
            assertEquals(402L, session[23])
            assertEquals(17_500L, session[15])
        }
    }

    @Test
    fun recordsFollowTheTrack() {
        val records = messages(assertNotNull(activity().data())).filter { it.first == 20 }.map { it.second }
        assertEquals(track.size, records.size)
        val first = records.first()
        val p = track.first()
        assertTrue(abs(first.getValue(0) * 180 / 2_147_483_648.0 - p.coordinate.latitude) < 1e-6)
        assertTrue(abs(first.getValue(1) * 180 / 2_147_483_648.0 - p.coordinate.longitude) < 1e-6)
        assertTrue(abs(first.getValue(2) / 5.0 - 500 - p.altitude) <= 0.11)
        assertEquals(floor(p.timestamp).toLong(), first.getValue(253) + FitActivity.EPOCH)
        // Zeit steigt immer, Strecke nie rückwärts und am Ende die des Tages
        assertTrue(records.zipWithNext().all { (a, b) -> a.getValue(253) < b.getValue(253) && a.getValue(5) <= b.getValue(5) })
        assertEquals(543_210L, records.last()[5])
    }

    @Test
    fun severalPointsInOneSecondBecomeOne() {
        val whole = track.map { it.copy(timestamp = floor(it.timestamp)) }
        val records = messages(assertNotNull(activity(whole.flatMap { listOf(it, it.copy(timestamp = it.timestamp + 0.3)) }).data())).filter { it.first == 20 }
        assertEquals(track.size, records.size)
        assertEquals(543_210L, records.last().second[5])
    }

    @Test
    fun tooFewPointsGiveNoFile() {
        assertNull(activity(track.take(1)).data())
        assertNull(activity(emptyList()).data())
    }

    @Test
    fun fileNameHasDateAndTime() {
        val date = Instant.parse("2026-12-28T08:05:00Z").epochSecond.toDouble()
        assertEquals("Skitag_2026-12-28_0905.fit", FitActivity.fileName(date, ZoneId.of("Europe/Vienna")))
    }
}
