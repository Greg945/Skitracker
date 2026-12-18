package com.greg.skitracker.core.power

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.ResortManifest
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.ActivityReading
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.min

/** Akku-Profil. Bestimmt, wie genau und wie oft GPS in jedem Zustand misst. */
@Serializable
enum class PowerProfile {
    @SerialName("batterySaver") BATTERY_SAVER,
    @SerialName("balanced") BALANCED,
    @SerialName("precise") PRECISE,
    @SerialName("custom") CUSTOM,
}

/** Einstellungen, die die [PowerPolicy] braucht. Fehlende Felder bekommen beim Lesen den Standardwert. */
@Serializable
data class PowerSettings(
    val profile: PowerProfile = PowerProfile.BALANCED,
    /** GPS im Lift drosseln. */
    val throttleInLift: Boolean = true,
    /** Bei längerem Stillstand GPS auf Minimum (Auto-Pause). */
    val autoPause: Boolean = true,
    val customAccuracy: LocationConfiguration.Accuracy = LocationConfiguration.Accuracy.BEST,
    val customDistanceFilter: Double = 5.0,
    /** Technik-Analyse mit den Bewegungssensoren (nicht im Akku-Sparer). */
    val motionAnalysis: Boolean = true,
) {
    val usesMotionSensors: Boolean
        get() = profile == PowerProfile.PRECISE || (motionAnalysis && profile != PowerProfile.BATTERY_SAVER)

    companion object {
        val standard = PowerSettings()
    }
}

/**
 * Steuert GPS je nach erkanntem Zustand: Fahrt (genau), Lift (gedrosselt), Stillstand (Minimum).
 * Gegenstück zu `Core/Power/PowerPolicy.swift`.
 */
class PowerPolicy(var settings: PowerSettings = PowerSettings.standard, var tuning: Tuning = Tuning()) {
    enum class State { MOVING, LIFT, STATIONARY }

    data class Tuning(
        val stationarySpeed: Double = 0.8,
        val stationaryAfter: Double = 120.0,
        val liftClimbRate: Double = 0.5,
        val liftWindow: Double = 30.0,
        val liftExitWindow: Double = 8.0,
        val liftExitClimbRate: Double = 0.15,
        val wakeSpeed: Double = 1.5,
        val wakeAltitudeChange: Double = 4.0,
        val minSwitchInterval: Double = 20.0,
    )

    var state = State.MOVING
        private set
    private var lastSwitch: Time? = null
    private var stillSince: Time? = null
    private var stillAltitude: Double? = null
    private val altitudes = mutableListOf<Pair<Time, Double>>()
    private var lastSpeed: Double? = null

    /** GPS-Einstellung für den aktuellen Zustand. */
    val configuration: LocationConfiguration get() = configuration(state, settings)

    /** Verarbeitet ein Ereignis. Gibt die neue GPS-Einstellung zurück, wenn sie sich ändert. */
    fun process(event: SensorEvent): LocationConfiguration? {
        val before = configuration
        val time = event.timestamp
        when (event) {
            is SensorEvent.Location -> {
                event.reading.speed?.let { lastSpeed = it }
                val v = event.reading.speed ?: lastSpeed ?: 0.0
                if (v >= tuning.wakeSpeed && state == State.STATIONARY) wake(time)
                if (v < tuning.stationarySpeed) {
                    if (stillSince == null) {
                        stillSince = time; stillAltitude = altitudes.lastOrNull()?.second
                    }
                } else if (v >= tuning.wakeSpeed || state != State.STATIONARY) {
                    stillSince = null
                }
            }
            is SensorEvent.Altitude -> {
                val rel = event.reading.relativeAltitude
                altitudes.add(time to rel)
                altitudes.removeAll { time - it.first > tuning.liftWindow }
                val base = stillAltitude
                if (state == State.STATIONARY && base != null && abs(rel - base) >= tuning.wakeAltitudeChange) wake(time)
                if (stillSince != null && stillAltitude == null) stillAltitude = rel
            }
            is SensorEvent.Activity -> {
                val r = event.reading
                if (state == State.STATIONARY && r.confidence != ActivityReading.Confidence.LOW &&
                    r.kind in listOf(
                        ActivityReading.Kind.WALKING, ActivityReading.Kind.RUNNING,
                        ActivityReading.Kind.AUTOMOTIVE, ActivityReading.Kind.CYCLING,
                    )
                ) wake(time)
            }
            is SensorEvent.AbsoluteAltitude, is SensorEvent.Motion -> Unit
        }
        update(time)
        val after = configuration
        return if (after != before) after else null
    }

    private fun wake(time: Time) {
        stillSince = null
        stillAltitude = null
        set(State.MOVING, time)
    }

    private fun update(time: Time) {
        val since = stillSince
        if (settings.autoPause && since != null && time - since >= tuning.stationaryAfter && state != State.STATIONARY) {
            set(State.STATIONARY, time)
            return
        }
        if (state == State.STATIONARY) return
        if (state == State.LIFT) {
            val recent = climbRate(tuning.liftExitWindow)
            if (recent != null && recent < tuning.liftExitClimbRate) {
                set(State.MOVING, time)
                return
            }
        }
        val climbing = climbRate(tuning.liftWindow)?.let { it >= tuning.liftClimbRate } ?: false
        val target = if (climbing) State.LIFT else State.MOVING
        if (target != state && time - (lastSwitch ?: Double.NEGATIVE_INFINITY) >= tuning.minSwitchInterval) set(target, time)
    }

    private fun climbRate(window: Double): Double? {
        val last = altitudes.lastOrNull() ?: return null
        val first = altitudes.firstOrNull { last.first - it.first <= window } ?: return null
        val dt = last.first - first.first
        if (dt < window * 0.6) return null
        return (last.second - first.second) / dt
    }

    private fun set(s: State, time: Time) {
        if (s == state) return
        state = s
        lastSwitch = time
    }

    companion object {
        fun configuration(state: State, settings: PowerSettings): LocationConfiguration {
            val profile = settings.profile
            return when (state) {
                State.MOVING -> when (profile) {
                    PowerProfile.BATTERY_SAVER -> LocationConfiguration.batterySaver
                    PowerProfile.BALANCED -> LocationConfiguration.balanced
                    PowerProfile.PRECISE -> LocationConfiguration.precise
                    PowerProfile.CUSTOM -> LocationConfiguration(settings.customAccuracy, settings.customDistanceFilter)
                }
                State.LIFT -> {
                    if (!settings.throttleInLift) return configuration(State.MOVING, settings)
                    when (profile) {
                        PowerProfile.BATTERY_SAVER -> LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 80.0)
                        PowerProfile.PRECISE -> LocationConfiguration(LocationConfiguration.Accuracy.TEN_METERS, 10.0)
                        else -> LocationConfiguration.idle
                    }
                }
                State.STATIONARY -> when (profile) {
                    PowerProfile.BATTERY_SAVER -> LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 200.0)
                    PowerProfile.PRECISE -> LocationConfiguration.idle
                    else -> LocationConfiguration(LocationConfiguration.Accuracy.HUNDRED_METERS, 100.0)
                }
            }
        }
    }
}

/** Einstellungen für Auto-Start und Auto-Stopp (Standard aus). */
@Serializable
data class AutomationSettings(
    val autoStart: Boolean = false,
    val startMode: StartMode = StartMode.ASK,
    val autoStop: Boolean = false,
    /** Nach einem wahrscheinlichen Sturz „Alles in Ordnung?“ fragen. */
    val fallHint: Boolean = true,
) {
    @Serializable
    enum class StartMode {
        /** Mitteilung „Skitag starten?“ */
        @SerialName("ask") ASK,

        /** Direkt starten */
        @SerialName("automatic") AUTOMATIC,
    }

    companion object {
        val standard = AutomationSettings()
    }
}

/** Die Fläche um ein Skigebiet, die für den Auto-Start überwacht wird. */
data class ResortRegion(val id: String, val center: GeoPoint, val radius: Double) {
    fun contains(p: GeoPoint) = GeoMath.distance(center, p) <= radius

    companion object {
        fun around(manifest: ResortManifest, maxRadius: Double = 10_000.0): ResortRegion? {
            if (manifest.bbox.size != 4) return null
            val b = manifest.bbox
            val center = GeoPoint((b[1] + b[3]) / 2, (b[0] + b[2]) / 2)
            val corner = GeoPoint(b[3], b[2])
            return ResortRegion(manifest.id, center, min(GeoMath.distance(center, corner), maxRadius))
        }
    }
}

/** Wann ein laufender Skitag automatisch endet. */
data class AutoStopRule(
    val earliestHour: Int = 15,
    val idleDuration: Double = 45 * 60.0,
    val outsideDuration: Double = 20 * 60.0,
    val zone: ZoneId = ZoneId.systemDefault(),
) {
    enum class Reason { LEFT_RESORT, IDLE_IN_AFTERNOON }

    fun shouldStop(now: Time, lastMovement: Time?, leftResortAt: Time?): Reason? {
        if (leftResortAt != null && now - leftResortAt >= outsideDuration) return Reason.LEFT_RESORT
        if (lastMovement != null && now - lastMovement >= idleDuration &&
            Instant.ofEpochSecond(now.toLong()).atZone(zone).hour >= earliestHour
        ) return Reason.IDLE_IN_AFTERNOON
        return null
    }
}

/** Gemessener Akkuverbrauch je Profil (Prozentpunkte pro Stunde). */
@Serializable
data class BatteryStats(val entries: Map<PowerProfile, Entry> = emptyMap()) {
    @Serializable
    data class Entry(val hours: Double = 0.0, val percent: Double = 0.0) {
        val perHour: Double? get() = if (hours >= 0.25) percent / hours else null
    }

    /** Ein Messabschnitt: Akkustand vorher/nachher (0…1), Dauer in s. Laden wird ignoriert. */
    fun recording(profile: PowerProfile, start: Double, end: Double, duration: Double): BatteryStats {
        if (start < 0 || end < 0 || end > start || duration <= 60) return this
        val old = entries[profile] ?: Entry()
        return BatteryStats(entries + (profile to Entry(old.hours + duration / 3600, old.percent + (start - end) * 100)))
    }

    fun perHour(profile: PowerProfile): Double? = entries[profile]?.perHour
}
