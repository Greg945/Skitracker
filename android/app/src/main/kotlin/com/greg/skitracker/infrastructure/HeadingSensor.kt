package com.greg.skitracker.infrastructure

import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.geo.Compass

/**
 * Blickrichtung für Karte und Pistenplan (wie `LiveCompass.swift`). Misst nur zwischen [start] und [stop]; meldet sich ab [STEP] Grad Änderung.
 * [location]: eigener Standort, damit es geografisch statt magnetisch Nord wird.
 */
class HeadingSensor(context: Context, private val location: () -> GeoPoint?, private val onChange: (Double) -> Unit) : SensorEventListener {
    private val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val display = (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager).getDisplay(Display.DEFAULT_DISPLAY)
    private val rotation = FloatArray(9)
    private var shown: Double? = null
    private var declination: Double? = null

    /** Ohne Magnetsensor gibt es keine Blickrichtung. */
    fun start() {
        val sensor = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) ?: return
        manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI, Handler(Looper.getMainLooper()))
    }

    fun stop() = manager.unregisterListener(this)

    override fun onSensorChanged(event: SensorEvent) {
        SensorManager.getRotationMatrixFromVector(rotation, event.values)
        if (declination == null) declination = location()?.let {
            GeomagneticField(it.latitude.toFloat(), it.longitude.toFloat(), 2000f, System.currentTimeMillis()).declination.toDouble()
        }
        val heading = Compass.normalized(Compass.heading(rotation, display?.rotation ?: 0) + (declination ?: 0.0))
        if (shown?.let { Compass.difference(it, heading) < STEP } == true) return
        shown = heading
        onChange(heading)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private companion object { const val STEP = 3.0 }
}
