package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.geo.LocalFrame
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.Quaternion
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Binärformat einer fusionierten Abfahrt (wie `FusedRunCodec.swift`, docs/formats.md):
 * Version (UInt8), Länge (UInt32) + JSON-Kopf, Anzahl (UInt32), je Messung Float32 (v1: 60 Byte, v2: 68 Byte).
 * Little Endian. `startDate` im Kopf als Sekunden seit 2001 (Swift-Standard).
 */
object FusedRunCodec {
    const val VERSION: Int = 2
    const val BYTES_PER_SAMPLE = 68
    fun bytesPerSample(version: Int) = if (version == 1) 60 else 68

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }

    @Serializable
    private data class Header(
        val startDate: Double,
        val frame: LocalFrame,
        val quality: FusedRun.Quality,
        val algorithmVersion: Int,
    )

    fun encode(run: FusedRun): ByteArray {
        val header = json.encodeToString(
            Header.serializer(),
            Header(run.startDate - ImuFileCodec.APPLE_EPOCH, run.frame, run.quality, run.algorithmVersion),
        ).toByteArray()
        val b = ByteBuffer.allocate(9 + header.size + run.samples.size * BYTES_PER_SAMPLE).order(ByteOrder.LITTLE_ENDIAN)
        b.put(VERSION.toByte())
        b.putInt(header.size)
        b.put(header)
        b.putInt(run.samples.size)
        for (s in run.samples) {
            for (v in doubleArrayOf(
                s.t, s.east, s.north, s.up, s.vEast, s.vNorth, s.vUp,
                s.attitude.x, s.attitude.y, s.attitude.z, s.attitude.w,
                s.sigmaEast, s.sigmaNorth, s.sigmaUp, s.bodySpeed,
                s.imuForceLateral ?: Double.NaN, s.imuForceUp ?: Double.NaN,
            )) b.putFloat(v.toFloat())
        }
        return b.array()
    }

    fun decode(data: ByteArray): FusedRun? {
        if (data.size < 9) return null
        val version = data[0].toInt() and 0xFF
        if (version != 1 && version != VERSION) return null
        val size = bytesPerSample(version)
        val b = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        val jsonLength = b.getInt(1)
        if (jsonLength < 0 || 5 + jsonLength + 4 > data.size) return null
        val header = runCatching {
            json.decodeFromString(Header.serializer(), String(data, 5, jsonLength))
        }.getOrNull() ?: return null
        var o = 5 + jsonLength
        val count = b.getInt(o)
        o += 4
        if (count < 0 || o.toLong() + count.toLong() * size > data.size) return null
        val samples = ArrayList<FusedRun.Sample>(count)
        for (i in 0 until count) {
            val base = o + i * size
            fun f(k: Int) = b.getFloat(base + 4 * k).toDouble()
            fun optional(k: Int): Double? = if (size > 4 * k) f(k).takeUnless { it.isNaN() } else null
            samples += FusedRun.Sample(
                f(0), f(1), f(2), f(3), f(4), f(5), f(6), Quaternion(f(7), f(8), f(9), f(10)),
                f(11), f(12), f(13), f(14), optional(15), optional(16),
            )
        }
        return FusedRun(header.startDate + ImuFileCodec.APPLE_EPOCH, header.frame, samples, header.quality, header.algorithmVersion)
    }
}
