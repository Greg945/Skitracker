package com.greg.skitracker.infrastructure

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
import androidx.core.content.ContextCompat
import com.greg.skitracker.core.sensors.LabSensor
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.sqrt

/**
 * Liest einen Sensor für das Sensor-Labor mit voller Rate (wie `LabSensorReader.swift`), nur solange die Ansicht offen ist; mit der
 * Aufzeichnung hat das nichts zu tun. Die Werte passen zu `LabSensor.channels`, fehlende sind `NaN`. Vorzeichen wie auf dem iPhone
 * (flach liegend zeigt z bei der Schwerkraft −9,81), damit sich Messungen beider Handys vergleichen lassen.
 *
 * [onSample]: Zeit in Sekunden seit dem Systemstart und die Werte, auf dem Hauptthread.
 */
class LabSensorReader(private val context: Context, private val onSample: (Double, List<Double>) -> Unit) : SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val location = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var sensor: LabSensor? = null
    private var pressureStart: Double? = null
    /** Höhen-Vergleich: letzte GPS-Höhe; das Barometer beginnt bei der ersten und läuft danach nur relativ weiter. */
    private var gpsAltitude = Double.NaN
    private var barometer: Double? = null
    private var barometerAnchor: Double? = null
    private var declination = Double.NaN
    private val matrix = FloatArray(9)

    var error: String? = null
        private set

    fun start(sensor: LabSensor, rate: Int) {
        stop()
        this.sensor = sensor
        error = null
        if (!isAvailable(context, sensor)) {
            error = "Dieser Sensor ist auf diesem Gerät nicht verfügbar."
            return
        }
        if (sensor == LabSensor.HEADING) declination = lastDeclination()
        type(sensor)?.let { t ->
            val period = if (sensor.supportsRate) 1_000_000 / rate.coerceAtLeast(1) else if (sensor == LabSensor.HEADING) 100_000 else 1_000_000
            sensors.registerListener(this, sensors.getDefaultSensor(t), period)
        }
        if (sensor == LabSensor.GPS || sensor == LabSensor.ALTITUDE_COMPARISON) startLocation()
    }

    fun stop() {
        sensors.unregisterListener(this)
        location.removeUpdates(gps)
        pressureStart = null
        gpsAltitude = Double.NaN
        barometer = null
        barometerAnchor = null
    }

    @SuppressLint("MissingPermission")
    private fun startLocation() {
        if (!mayLocate) {
            error = "Kein Zugriff auf den Standort (Android-Einstellungen → Apps → Skitracker → Berechtigungen)."
            return
        }
        if (!location.isProviderEnabled(LocationManager.GPS_PROVIDER)) error = "Der Standort ist in den Schnelleinstellungen ausgeschaltet."
        runCatching { location.requestLocationUpdates(LocationManager.GPS_PROVIDER, 0L, 0f, gps, Looper.getMainLooper()) }
    }

    private val mayLocate get() =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private val gps = LocationListener { loc ->
        val r = LiveLocationSource.reading(loc)
        val time = loc.elapsedRealtimeNanos / 1e9
        if (sensor == LabSensor.ALTITUDE_COMPARISON) {
            gpsAltitude = r.altitude ?: Double.NaN
            emitComparison(time)
        } else {
            onSample(time, listOf(r.speed?.times(3.6), r.altitude, r.horizontalAccuracy, r.verticalAccuracy, r.speedAccuracy?.times(3.6), r.course,
                r.coordinate.latitude, r.coordinate.longitude).map { it ?: Double.NaN })
        }
    }

    override fun onSensorChanged(e: SensorEvent) {
        val v = e.values
        val time = e.timestamp / 1e9
        when (sensor) {
            LabSensor.ACCELERATION, LabSensor.LINEAR_ACCELERATION -> onSample(time, vector(v, -1.0, magnitude = true))
            LabSensor.GRAVITY -> onSample(time, vector(v, -1.0, magnitude = false))
            LabSensor.GYROSCOPE -> onSample(time, vector(v, 180 / Math.PI, magnitude = true))
            LabSensor.MAGNETOMETER -> onSample(time, vector(v, 1.0, magnitude = true))
            LabSensor.ATTITUDE -> {
                SensorManager.getRotationMatrixFromVector(matrix, v)
                // Drehsinn wie auf dem iPhone: Oberkante hoch, rechte Kante tief und Drehung nach links sind positiv.
                onSample(time, listOf(asin(matrix[7].coerceIn(-1f, 1f)), atan2(-matrix[6], matrix[8]), -atan2(matrix[1], matrix[4])).map { Math.toDegrees(it.toDouble()) })
            }
            LabSensor.HEADING -> {
                SensorManager.getRotationMatrixFromVector(matrix, v)
                val magnetic = (Math.toDegrees(atan2(matrix[1], matrix[4]).toDouble()) + 360) % 360
                val accuracy = v.getOrNull(4)?.takeIf { it >= 0 }?.let { Math.toDegrees(it.toDouble()) } ?: Double.NaN
                onSample(time, listOf(magnetic, (magnetic + declination + 360) % 360, accuracy))
            }
            LabSensor.PRESSURE, LabSensor.ALTITUDE_COMPARISON -> {
                val altitude = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, v[0]).toDouble()
                val relative = altitude - (pressureStart ?: altitude.also { pressureStart = it })
                if (sensor == LabSensor.PRESSURE) onSample(time, listOf(v[0].toDouble(), relative)) else { barometer = relative; emitComparison(time) }
            }
            LabSensor.GPS, null -> {}
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun emitComparison(time: Double) {
        val relative = barometer
        if (relative != null && barometerAnchor == null && gpsAltitude.isFinite()) barometerAnchor = gpsAltitude - relative
        val anchor = barometerAnchor
        onSample(time, listOf(gpsAltitude, if (relative != null && anchor != null) anchor + relative else Double.NaN))
    }

    private fun vector(v: FloatArray, factor: Double, magnitude: Boolean): List<Double> {
        val (x, y, z) = List(3) { v[it] * factor }
        return if (magnitude) listOf(x, y, z, sqrt(x * x + y * y + z * z)) else listOf(x, y, z)
    }

    /** Abweichung zwischen magnetisch und geografisch Nord am letzten bekannten Ort, sonst `NaN`. */
    @SuppressLint("MissingPermission")
    private fun lastDeclination(): Double {
        if (!mayLocate) return Double.NaN
        val here = runCatching { location.getLastKnownLocation(LocationManager.GPS_PROVIDER) }.getOrNull() ?: return Double.NaN
        return GeomagneticField(here.latitude.toFloat(), here.longitude.toFloat(), here.altitude.toFloat(), System.currentTimeMillis()).declination.toDouble()
    }

    companion object {
        private fun type(sensor: LabSensor): Int? = when (sensor) {
            LabSensor.ACCELERATION -> Sensor.TYPE_ACCELEROMETER
            LabSensor.LINEAR_ACCELERATION -> Sensor.TYPE_LINEAR_ACCELERATION
            LabSensor.GRAVITY -> Sensor.TYPE_GRAVITY
            LabSensor.GYROSCOPE -> Sensor.TYPE_GYROSCOPE
            LabSensor.ATTITUDE -> Sensor.TYPE_GAME_ROTATION_VECTOR
            LabSensor.PRESSURE, LabSensor.ALTITUDE_COMPARISON -> Sensor.TYPE_PRESSURE
            LabSensor.MAGNETOMETER -> Sensor.TYPE_MAGNETIC_FIELD
            LabSensor.HEADING -> Sensor.TYPE_ROTATION_VECTOR
            LabSensor.GPS -> null
        }

        fun isAvailable(context: Context, sensor: LabSensor): Boolean {
            val type = type(sensor) ?: return true
            return (context.getSystemService(Context.SENSOR_SERVICE) as SensorManager).getDefaultSensor(type) != null
        }
    }
}
