package com.greg.skitracker.infrastructure

import android.annotation.SuppressLint
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent as AndroidSensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationConfigurable
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.MotionFeatureExtractor
import com.greg.skitracker.core.sensors.MotionConfigurable
import com.greg.skitracker.core.sensors.ImuBatcher
import com.greg.skitracker.core.sensors.ImuSample
import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.sensors.MotionReading
import com.greg.skitracker.core.sensors.MotionSample
import com.greg.skitracker.core.sensors.MotionTuning
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.SensorSource
import com.greg.skitracker.core.sensors.Vector3
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.channels.trySendBlocking
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.emptyFlow

/** Zeitstempel eines Android-Sensorereignisses (Nanosekunden seit Systemstart) als Sekunden seit 1970. */
internal fun sensorTime(nanos: Long): Double =
    System.currentTimeMillis() / 1000.0 - (SystemClock.elapsedRealtimeNanos() - nanos) / 1e9

/**
 * GPS über den `LocationManager` (GPS-Anbieter, ohne Play-Dienste). Genauigkeit und Abstand stellt die
 * `PowerPolicy` über [configuration] ein (wie `LiveLocationSource.swift`).
 *
 * Höhe: Android liefert die Höhe über dem Ellipsoid (WGS84), iOS über dem Meer. Bis Android 14
 * (`AltitudeConverter`) gibt es keine Umrechnung im System, deshalb ziehen wir die Geoid-Höhe der Alpen ab
 * ([GEOID_ALPS], EGM96 bei Ischgl ≈ 47,5 m). DEVICE-VERIFY: Höhe am Berg gegen eine Lift-Bergstation prüfen.
 */
class LiveLocationSource(
    context: Context,
    initial: LocationConfiguration = LocationConfiguration.balanced,
) : SensorSource, LocationConfigurable {
    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var listener: LocationListener? = null

    override val name = "GPS"
    override val isAvailable: Boolean get() = manager.isProviderEnabled(LocationManager.GPS_PROVIDER)

    override var configuration: LocationConfiguration = initial
        set(value) {
            if (value == field) return
            field = value
            listener?.let { request(it) }
        }

    @SuppressLint("MissingPermission")
    private fun request(l: LocationListener) {
        manager.removeUpdates(l)
        val c = configuration
        val minTime = when (c.accuracy) {
            LocationConfiguration.Accuracy.HUNDRED_METERS -> 10_000L
            LocationConfiguration.Accuracy.TEN_METERS -> 2_000L
            else -> 1_000L
        }
        manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, minTime, c.distanceFilter.toFloat(), l, Looper.getMainLooper())
    }

    override fun events(): Flow<SensorEvent> = callbackFlow {
        val l = LocationListener { loc -> trySend(SensorEvent.Location(reading(loc))) }
        listener = l
        try {
            request(l)
        } catch (e: SecurityException) {
            close(e)
        }
        awaitClose {
            manager.removeUpdates(l)
            if (listener === l) listener = null
        }
    }

    companion object {
        const val GEOID_ALPS = 47.5

        fun reading(loc: Location): LocationReading {
            val o = Build.VERSION.SDK_INT >= 34 && loc.hasMslAltitude()
            val altitude = when {
                o -> loc.mslAltitudeMeters
                loc.hasAltitude() -> loc.altitude - GEOID_ALPS
                else -> null
            }
            return LocationReading(
                timestamp = loc.time / 1000.0,
                coordinate = GeoPoint(loc.latitude, loc.longitude),
                altitude = altitude,
                horizontalAccuracy = if (loc.hasAccuracy()) loc.accuracy.toDouble() else 100.0,
                verticalAccuracy = if (loc.hasVerticalAccuracy()) loc.verticalAccuracyMeters.toDouble() else null,
                speed = if (loc.hasSpeed()) loc.speed.toDouble() else null,
                speedAccuracy = if (loc.hasSpeedAccuracy()) loc.speedAccuracyMetersPerSecond.toDouble() else null,
                course = if (loc.hasBearing()) loc.bearing.toDouble() else null,
                courseAccuracy = if (loc.hasBearingAccuracy()) loc.bearingAccuracyDegrees.toDouble() else null,
            )
        }
    }
}

/**
 * Barometer (`TYPE_PRESSURE`) als relative Höhe wie `CMAltimeter`: Höhe seit dem Start in m, Druck in kPa.
 * Viele Android-Handys haben keins (dann `isAvailable = false`, die Engine nutzt GPS-Höhen).
 */
class LiveAltitudeSource(context: Context) : SensorSource {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val sensor: Sensor? = manager.getDefaultSensor(Sensor.TYPE_PRESSURE)

    override val name = "Barometer"
    override val isAvailable: Boolean get() = sensor != null

    override fun events(): Flow<SensorEvent> {
        val s = sensor ?: return emptyFlow()
        return callbackFlow {
            var reference: Double? = null
            var last = 0.0
            val listener = object : SensorEventListener {
                override fun onSensorChanged(e: AndroidSensorEvent) {
                    val t = sensorTime(e.timestamp)
                    if (t - last < 0.9) return   // ~1 Hz wie iOS
                    last = t
                    val hPa = e.values[0]
                    val alt = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, hPa).toDouble()
                    val ref = reference ?: alt.also { reference = it }
                    trySend(SensorEvent.Altitude(AltitudeReading(t, alt - ref, hPa / 10.0)))
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
            }
            manager.registerListener(listener, s, 1_000_000)
            awaitClose { manager.unregisterListener(listener) }
        }
    }
}

/**
 * Beschleunigung, Schwerkraft, Gyroskop und Lage (wie `LiveMotionSource.swift`). Rate je
 * `SensorPlan.MotionLevel` (25/50/100 Hz), immer verdichtet zu einem `MotionReading` pro Sekunde
 * (`MotionFeatureExtractor`); bei „Technik“ und „Maximal“ zusätzlich die Rohdaten als `ImuBatch`
 * (ein Paket pro Sekunde).
 *
 * Android misst in m/s² und mit umgekehrtem Vorzeichen als iOS (das in g rechnet, Schwerkraft liegend =
 * (0, 0, −1)); umgerechnet wird hier. Die Lage kommt aus `TYPE_GAME_ROTATION_VECTOR` (ohne Magnetometer, wie
 * iOS xArbitraryZVertical) und dreht Gerät → Referenz. Im Lift und in Pausen angehalten ([isPaused]),
 * außer der Plan will sie dort.
 * DEVICE-VERIFY: erreichte Rate bei 100 Hz, Verbrauch je Rate, Updates im Hintergrund (Redmi Note 10 Pro).
 */
class LiveMotionSource(
    context: Context,
    level: SensorPlan.MotionLevel = SensorPlan.MotionLevel.BASIC,
    private val tuning: MotionTuning = MotionTuning.standard,
) : SensorSource, MotionConfigurable {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val linear = manager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
    private val gravity = manager.getDefaultSensor(Sensor.TYPE_GRAVITY)
    private val gyro = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val rotation = manager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private var active: Pair<SensorEventListener, Handler>? = null
    private var running = false

    override val name = "Bewegungssensoren"
    override val isAvailable: Boolean get() = linear != null && gravity != null && gyro != null

    @Volatile
    override var isPaused: Boolean = false
        set(value) {
            if (value == field) return
            field = value
            restart()
        }

    @Volatile
    override var motionLevel: SensorPlan.MotionLevel = level
        set(value) {
            if (value == field) return
            field = value
            restart()
        }

    /** Wird im Sensor-Thread gelesen; beim Neustart ersetzt. */
    @Volatile private var raw = false
    @Volatile private var batcher = ImuBatcher()

    @Synchronized
    private fun restart() {
        val (listener, handler) = active ?: return
        if (running) {
            manager.unregisterListener(listener)
            running = false
        }
        if (isPaused || motionLevel == SensorPlan.MotionLevel.OFF) return
        raw = motionLevel.storesRaw
        batcher = ImuBatcher()
        val period = (1_000_000 / motionLevel.sampleRate).toInt()
        val list = if (raw) listOf(gravity, gyro, rotation, linear) else listOf(gravity, gyro, linear)
        for (s in list) if (s != null) manager.registerListener(listener, s, period, handler)
        running = true
    }

    override fun events(): Flow<SensorEvent> {
        if (!isAvailable) return emptyFlow()
        return callbackFlow {
            val thread = HandlerThread("Skitracker.motion").apply { start() }
            val handler = Handler(thread.looper)
            val extractor = MotionFeatureExtractor(tuning)
            var g = Vector3(0.0, 0.0, -1.0)
            var rot = Vector3(0.0, 0.0, 0.0)
            var q = Quaternion(0.0, 0.0, 0.0, 1.0)
            val listener = object : SensorEventListener {
                override fun onSensorChanged(e: AndroidSensorEvent) {
                    val v = e.values
                    when (e.sensor.type) {
                        Sensor.TYPE_GRAVITY -> g = Vector3(-v[0] / G, -v[1] / G, -v[2] / G)
                        Sensor.TYPE_GYROSCOPE -> rot = Vector3(v[0].toDouble(), v[1].toDouble(), v[2].toDouble())
                        Sensor.TYPE_GAME_ROTATION_VECTOR -> {
                            val w = if (v.size > 3) v[3].toDouble()
                            else kotlin.math.sqrt(maxOf(0.0, 1.0 - v[0] * v[0] - v[1] * v[1] - v[2] * v[2].toDouble()))
                            q = Quaternion(v[0].toDouble(), v[1].toDouble(), v[2].toDouble(), w)
                        }
                        Sensor.TYPE_LINEAR_ACCELERATION -> {
                            val user = Vector3(-v[0] / G, -v[1] / G, -v[2] / G)
                            val time = sensorTime(e.timestamp)
                            val sample = MotionSample(time, user, g, rot)
                            extractor.add(sample)?.let { f ->
                                trySendBlocking(SensorEvent.Motion(MotionReading(sample.time, f)))
                            }
                            if (raw) {
                                val uptime = e.timestamp / 1e9
                                val imu = ImuSample(uptime, g + user, rot, q)
                                val nowUptime = SystemClock.elapsedRealtimeNanos() / 1e9
                                batcher.add(imu, System.currentTimeMillis() / 1000.0, nowUptime)?.let { trySendBlocking(SensorEvent.Imu(it)) }
                            }
                        }
                    }
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
            }
            active = listener to handler
            restart()
            awaitClose {
                manager.unregisterListener(listener)
                running = false
                active = null
                thread.quitSafely()
            }
        }
    }

    companion object {
        private const val G = 9.80665
    }
}
