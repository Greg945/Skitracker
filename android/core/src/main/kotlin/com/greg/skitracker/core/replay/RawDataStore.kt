package com.greg.skitracker.core.replay

import com.greg.skitracker.core.sensors.ImuFileCodec
import java.io.File

/**
 * Rohdaten im Ordner „Replays“: belegter Platz, Aufräumen nach `SensorPlan.keepRawDays` und Löschen von Hand
 * (wie `RawDataStore.swift`). Gelöscht werden nur die großen IMU-Dateien (`.skimotion`); die `.skireplay`-Dateien
 * bleiben als Diagnose.
 */
class RawDataStore(val directory: File?) {
    data class Usage(val imuBytes: Long = 0, val replayBytes: Long = 0, val imuFiles: Int = 0)

    fun usage(): Usage {
        var imu = 0L
        var replay = 0L
        var count = 0
        for (f in files()) when (f.extension) {
            ImuFileCodec.FILE_EXTENSION -> { imu += f.length(); count++ }
            RawSensorRecorder.FILE_EXTENSION -> replay += f.length()
        }
        return Usage(imu, replay, count)
    }

    /** Löscht IMU-Dateien, die älter als [days] Tage sind. Gibt die Anzahl zurück. */
    fun removeImu(olderThanDays: Int, nowMillis: Long = System.currentTimeMillis(), keeping: Set<File> = emptySet()): Int {
        val limit = nowMillis - olderThanDays * 86_400_000L
        return files().count {
            it.extension == ImuFileCodec.FILE_EXTENSION && it.lastModified() < limit && it.absoluteFile !in keeping && it.delete()
        }
    }

    /** Löscht alle IMU-Dateien außer [keeping] (z. B. die der laufenden Aufnahme). */
    fun removeAllImu(keeping: Set<File> = emptySet()): Int =
        files().count { it.extension == ImuFileCodec.FILE_EXTENSION && it.absoluteFile !in keeping && it.delete() }

    private fun files(): List<File> = directory?.listFiles()?.filter { it.isFile } ?: emptyList()
}
