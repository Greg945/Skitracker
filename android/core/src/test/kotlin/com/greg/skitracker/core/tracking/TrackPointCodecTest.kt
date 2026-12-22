package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.APPLE_REFERENCE_OFFSET
import com.greg.skitracker.core.domain.GeoPoint
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class TrackPointCodecTest {
    private val p = TrackPoint(1_768_638_600.0, GeoPoint(46.98, 10.31), 2300.5, 12.25, 4.0)

    @Test
    fun roundTripWithoutMotion() {
        val data = TrackPointCodec.encode(listOf(p, p.copy(timestamp = p.timestamp + 1)))
        assertEquals(1 + 2 * 45, data.size)
        assertEquals(4, data[0].toInt())
        val back = TrackPointCodec.decode(data)
        assertEquals(p, back[0])
        assertNull(back[0].motion)
    }

    @Test
    fun roundTripWithMotion() {
        val m = PointMotion(0.5, 2, 1.8, 0.4)
        val data = TrackPointCodec.encode(listOf(p.copy(motion = m), p))
        assertEquals(1 + 2 * 73, data.size)
        assertEquals(5, data[0].toInt())
        val back = TrackPointCodec.decode(data)
        assertEquals(0.5, back[0].motion!!.yawRate, 1e-6)
        assertEquals(2, back[0].motion!!.turnSwitches)
        assertNull(back[1].motion)
    }

    @Test
    fun altitudeFieldsAndLeanRoundTrip() {
        val q = p.copy(
            motion = PointMotion(0.5, 2, 1.8, 0.4, lean = -32.0, radius = 18.0, meanYawRate = -0.3),
            altitudeSource = AltitudeSource.GPS, gpsAltitude = 2301.0, gpsVerticalAccuracy = 4.5,
        )
        val back = TrackPointCodec.decode(TrackPointCodec.encode(listOf(q)))[0]
        assertEquals(-32.0, back.motion!!.lean!!, 1e-4)
        assertEquals(18.0, back.motion!!.radius!!, 1e-4)
        assertEquals(AltitudeSource.GPS, back.altitudeSource)
        assertEquals(2301.0, back.gpsAltitude!!, 1e-3)
        assertEquals(4.5, back.gpsVerticalAccuracy!!, 1e-4)
    }

    /** Alte Version 1 (36 Byte) bleibt lesbar. */
    @Test
    fun decodesLegacyVersion1() {
        val b = ByteBuffer.allocate(1 + 36).order(ByteOrder.LITTLE_ENDIAN)
        b.put(1)
        b.putDouble(p.timestamp - APPLE_REFERENCE_OFFSET); b.putDouble(46.98); b.putDouble(10.31)
        b.putFloat(2300.5f); b.putFloat(12.25f); b.putFloat(4f)
        val back = TrackPointCodec.decode(b.array())
        assertEquals(1, back.size)
        assertEquals(2300.5, back[0].altitude, 1e-3)
        assertNull(back[0].altitudeSource)
    }

    /** Layout wie iOS: Version, dann Float64 Zeit seit 2001, lat, lon, Float32 … (Little Endian). */
    @Test
    fun byteLayoutMatchesIOS() {
        val data = TrackPointCodec.encode(listOf(p))
        val b = ByteBuffer.wrap(data, 1, data.size - 1).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(p.timestamp - APPLE_REFERENCE_OFFSET, b.getDouble())
        assertEquals(46.98, b.getDouble())
        assertEquals(10.31, b.getDouble())
        assertEquals(2300.5f, b.getFloat())
        assertEquals(12.25f, b.getFloat())
        assertEquals(4.0f, b.getFloat())
    }
}
