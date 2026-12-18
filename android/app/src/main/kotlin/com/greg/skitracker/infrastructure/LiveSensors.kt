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
import com.greg.skitracker.core.sensors.MotionPausable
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
 * Beschleunigung, Schwerkraft und Gyroskop mit 25 Hz, verdichtet zu einem `MotionReading` pro Sekunde
 * (`MotionFeatureExtractor`, wie `LiveMotionSource.swift`). Android misst in m/s² und mit umgekehrtem
 * Vorzeichen als iOS (das in g rechnet, Schwerkraft liegend = (0, 0, −1)); umgerechnet wird hier.
 * Im Lift und in Pausen angehalten ([isPaused]).
 */
class LiveMotionSource(context: Context, private val tuning: MotionTuning = MotionTuning.standard) :
    SensorSource, MotionPausable {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val linear = manager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
    private val gravity = manager.getDefaultSensor(Sensor.TYPE_GRAVITY)
    private val gyro = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private var active: Pair<SensorEventListener, Handler>? = null

    override val name = "Bewegungssensoren"
    override val isAvailable: Boolean get() = linear != null && gravity != null && gyro != null

    @Volatile
    override var isPaused: Boolean = false
        set(value) {
            if (value == field) return
            field = value
            val (listener, handler) = active ?: return
            if (value) manager.unregisterListener(listener) else register(listener, handler)
        }

    private fun register(listener: SensorEventListener, handler: Handler) {
        for (s in listOf(gravity, gyro, linear)) manager.registerListener(listener, s, SAMPLE_PERIOD_US, handler)
    }

    override fun events(): Flow<SensorEvent> {
        if (!isAvailable) return emptyFlow()
        return callbackFlow {
            val thread = HandlerThread("Skitracker.motion").apply { start() }
            val handler = Handler(thread.looper)
            val extractor = MotionFeatureExtractor(tuning)
            var g = Vector3(0.0, 0.0, -1.0)
            var rot = Vector3(0.0, 0.0, 0.0)
            val listener = object : SensorEventListener {
                override fun onSensorChanged(e: AndroidSensorEvent) {
                    val v = e.values
                    when (e.sensor.type) {
                        Sensor.TYPE_GRAVITY -> g = Vector3(-v[0] / G, -v[1] / G, -v[2] / G)
                        Sensor.TYPE_GYROSCOPE -> rot = Vector3(v[0].toDouble(), v[1].toDouble(), v[2].toDouble())
                        Sensor.TYPE_LINEAR_ACCELERATION -> {
                            val sample = MotionSample(sensorTime(e.timestamp), Vector3(-v[0] / G, -v[1] / G, -v[2] / G), g, rot)
                            extractor.add(sample)?.let { f ->
                                trySendBlocking(SensorEvent.Motion(MotionReading(sample.time, f)))
                            }
                        }
                    }
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
            }
            active = listener to handler
            if (!isPaused) register(listener, handler)
            awaitClose {
                manager.unregisterListener(listener)
                active = null
                thread.quitSafely()
            }
        }
    }

    companion object {
        const val SAMPLE_PERIOD_US = 40_000   // 25 Hz
        private const val G = 9.80665
    }
}
