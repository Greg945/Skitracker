package com.greg.skitracker.core.power

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.ResortManifest
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.ActivityReading
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.tracking.AltitudeSource
import com.greg.skitracker.core.tracking.VerticalEstimator
import com.greg.skitracker.core.tracking.VerticalTuning
import kotlin.math.max
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.min

/** Akku-Profil: Vorlage für den [SensorPlan]. Rohwert `precise` heißt in der App „Maximal“. */
@Serializable
enum class PowerProfile {
    @SerialName("batterySaver") BATTERY_SAVER,
    @SerialName("balanced") BALANCED,
    @SerialName("technique") TECHNIQUE,
    @SerialName("precise") PRECISE,
    @SerialName("custom") CUSTOM;

    val raw: String
        get() = when (this) {
            BATTERY_SAVER -> "batterySaver"; BALANCED -> "balanced"; TECHNIQUE -> "technique"; PRECISE -> "precise"; CUSTOM -> "custom"
        }

    companion object {
        /** Die Vorlagen in der Reihenfolge der Einstellungen (ohne „Benutzerdefiniert“). */
        val templates = listOf(BATTERY_SAVER, BALANCED, TECHNIQUE, PRECISE)
    }
}

/** Einstellungen, die die [PowerPolicy] braucht. Fehlende Felder bekommen beim Lesen den Standardwert. */
@Serializable
data class PowerSettings(
    val profile: PowerProfile = PowerProfile.BALANCED,
    /** GPS im Lift drosseln (gilt für die Vorlagen; bei „Benutzerdefiniert“ steht es im [customPlan]). */
    val throttleInLift: Boolean = true,
    /** Bei längerem Stillstand GPS auf Minimum (Auto-Pause). Wie [throttleInLift]. */
    val autoPause: Boolean = true,
    /** Altes „Benutzerdefiniert“ (vor dem [SensorPlan]): GPS während der Fahrt. */
    val customAccuracy: LocationConfiguration.Accuracy = LocationConfiguration.Accuracy.BEST,
    val customDistanceFilter: Double = 5.0,
    /** Technik-Analyse; schaltet sie im Profil „Ausgewogen“ ab. */
    val motionAnalysis: Boolean = true,
    /** Plan für „Benutzerdefiniert“ (null = aus den alten Feldern und „Ausgewogen“ abgeleitet). */
    val customPlan: SensorPlan? = null,
    /** „Maximal für heute“: an diesem Tag gilt „Maximal“, danach wieder [profile]. */
    val maximumForDay: Time? = null,
    /** Automatisch sparen bei wenig Akku oder Stromsparmodus. */
    val autoSave: AutoSave = AutoSave(),
) {
    /** Automatisch auf ein sparsameres Profil wechseln. Standard aus. */
    @Serializable
    data class AutoSave(
        /** Unter diesem Akkustand (%) sparen; null = nie. */
        val belowBatteryPercent: Int? = null,
        /** Im Stromsparmodus sparen. */
        val inLowPowerMode: Boolean = false,
        val fallbackProfile: PowerProfile = PowerProfile.BATTERY_SAVER,
    ) {
        val isEnabled: Boolean get() = belowBatteryPercent != null || inLowPowerMode

        sealed interface Reason {
            data class LowBattery(val percent: Int) : Reason
            data object LowPowerMode : Reason
        }

        /** Ob jetzt gespart werden soll. `battery`: Akkustand 0…1 (null = unbekannt, z. B. beim Laden). */
        fun reason(battery: Double?, lowPowerMode: Boolean): Reason? {
            val limit = belowBatteryPercent
            if (limit != null && battery != null && battery * 100 < limit) return Reason.LowBattery(limit)
            if (inLowPowerMode && lowPowerMode) return Reason.LowPowerMode
            return null
        }
    }

    /** Profil, das gerade gilt („Maximal für heute“ hat Vorrang). */
    fun activeProfile(now: Time = nowSeconds(), zone: ZoneId = ZoneId.systemDefault()): PowerProfile =
        if (isMaximumForToday(now, zone)) PowerProfile.PRECISE else profile

    fun isMaximumForToday(now: Time = nowSeconds(), zone: ZoneId = ZoneId.systemDefault()): Boolean =
        maximumForDay?.let { sameDay(it, now, zone) } ?: false

    /** Der gültige Plan (Vorlage des aktiven Profils oder der eigene Plan). */
    fun plan(now: Time = nowSeconds()): SensorPlan = plan(activeProfile(now))

    /** Plan eines Profils mit den Einstellungen des Nutzers (Lift-Drosselung, Auto-Pause, Technik). */
    fun plan(profile: PowerProfile): SensorPlan {
        if (profile == PowerProfile.CUSTOM) return customPlan ?: legacyCustomPlan
        var p = SensorPlan.template(profile)
        p = p.copy(throttleInLift = p.throttleInLift && throttleInLift, autoPause = p.autoPause && autoPause)
        if (profile == PowerProfile.BALANCED && !motionAnalysis) p = p.copy(motion = SensorPlan.MotionLevel.OFF)
        return p
    }

    private val legacyCustomPlan: SensorPlan
        get() = plan(PowerProfile.BALANCED).copy(runGPS = LocationConfiguration(customAccuracy, customDistanceFilter))

    /** Einstellungen beim automatischen Sparen: Ersatzprofil, „Maximal für heute“ ruht. */
    fun saving(): PowerSettings = copy(profile = autoSave.fallbackProfile, maximumForDay = null)

    /** Schlüssel für die Akku-Messung des gerade gültigen Plans. */
    fun batteryKey(now: Time = nowSeconds()): String {
        val p = activeProfile(now)
        return BatteryStats.key(p, plan(p))
    }

    /** Ob die Bewegungssensoren laufen sollen. */
    val usesMotionSensors: Boolean get() = plan().motion != SensorPlan.MotionLevel.OFF

    companion object {
        val standard = PowerSettings()
        fun nowSeconds(): Time = System.currentTimeMillis() / 1000.0
        fun sameDay(a: Time, b: Time, zone: ZoneId): Boolean =
            Instant.ofEpochMilli((a * 1000).toLong()).atZone(zone).toLocalDate() ==
                Instant.ofEpochMilli((b * 1000).toLong()).atZone(zone).toLocalDate()
    }
}

/**
 * Steuert GPS und Bewegungssensoren je nach erkanntem Zustand: Fahrt (genau), Lift (gedrosselt), Stillstand
 * (Minimum). Höhe für Steigraten aus dem [VerticalEstimator]. Gegenstück zu `Core/Power/PowerPolicy.swift`.
 */
class PowerPolicy(settings: PowerSettings = PowerSettings.standard, var tuning: Tuning = Tuning()) {
    enum class State { MOVING, LIFT, STATIONARY }

    data class Tuning(
        val stationarySpeed: Double = 0.8,
        val stationaryAfter: Double = 120.0,
        val liftClimbRate: Double = 0.5,
        val liftWindow: Double = 30.0,
        val liftExitWindow: Double = 8.0,
        val liftExitClimbRate: Double = 0.15,
        /** Bewegungssensoren schon starten, wenn es im Lift über so viele Sekunden nicht mehr steigt. */
        val liftEndingWindow: Double = 3.0,
        val wakeSpeed: Double = 1.5,
        val wakeAltitudeChange: Double = 4.0,
        /** So weit (m, und weiter als die gemeldete Genauigkeit) vom Ort der Pause weckt auch ohne Tempo: Grobe Ortungen haben oft
         *  keins, und ohne Barometer fehlt die Höhenänderung. Umsonst wecken kostet 2 min GPS, Verschlafen die Abfahrt (iOS 4.28). */
        val wakeDistance: Double = 50.0,
        val minSwitchInterval: Double = 20.0,
        /** Höhe kommt aus dem GPS: längere Fenster, sonst täuscht das GPS-Rauschen einen Lift vor oder beendet ihn. */
        val gpsLiftWindow: Double = 60.0,
        val gpsLiftEndingWindow: Double = 15.0,
        val gpsLiftExitWindow: Double = 20.0,
        val gpsWakeAltitudeChange: Double = 10.0,
        val vertical: VerticalTuning = VerticalTuning(),
        val maxAbsoluteAltitudeAccuracy: Double = 20.0,
        /** false: GPS läuft im Lift wie auf der Fahrt, egal was der Plan sagt (Testmodus Gehen). */
        val allowsLiftThrottle: Boolean = true,
    ) {
        val keepAltitudes: Double get() = max(liftWindow, gpsLiftWindow)
    }

    var settings: PowerSettings = settings
        set(value) {
            field = value
            plan = value.plan()
        }

    /** Gültiger Plan (beim Setzen der Einstellungen aufgelöst). */
    var plan: SensorPlan = settings.plan()
        private set

    var state = State.MOVING
        private set
    private var lastSwitch: Time? = null
    private var stillSince: Time? = null
    private var stillAltitude: Double? = null
    /** Ort, an dem die Pause begann. */
    private var stillAt: GeoPoint? = null
    private val altitudes = mutableListOf<Pair<Time, Double>>()
    val vertical = VerticalEstimator()
    private var seenModeChanges = 0
    private var lastSpeed: Double? = null

    /** GPS-Einstellung für den aktuellen Zustand. */
    val configuration: LocationConfiguration
        get() = plan.configuration(if (state == State.LIFT && !tuning.allowsLiftThrottle) State.MOVING else state)

    /** Im Lift, aber das Steigen hat aufgehört (Bergstation): gleich beginnt vermutlich die Abfahrt. */
    val liftEnding: Boolean
        get() {
            if (state != State.LIFT) return false
            val recent = climbRate(if (gpsMode) tuning.gpsLiftEndingWindow else tuning.liftEndingWindow) ?: return false
            return recent < tuning.liftExitClimbRate
        }

    /** Ob die Bewegungssensoren jetzt laufen sollen (Plan, Zustand, Ende der Liftfahrt). */
    val motionActive: Boolean get() = plan.motionActive(state, liftEnding)

    /** Höhe kommt gerade aus dem GPS (längere Fenster). */
    val gpsMode: Boolean get() = vertical.mode == AltitudeSource.GPS

    /** Verarbeitet ein Ereignis. Gibt die neue GPS-Einstellung zurück, wenn sie sich ändert. */
    fun process(event: SensorEvent): LocationConfiguration? {
        val before = configuration
        val time = event.timestamp
        when (event) {
            is SensorEvent.Location -> {
                val r = event.reading
                vertical.addGPS(r.altitude, r.verticalAccuracy, r.speed?.takeIf { it >= 0 }, time, tuning.vertical)
                if (gpsMode) recordAltitude(time)
                r.speed?.let { lastSpeed = it }
                val v = r.speed ?: lastSpeed ?: 0.0
                if (state == State.STATIONARY && (v >= tuning.wakeSpeed || movedAway(r))) wake(time)
                if (v < tuning.stationarySpeed) {
                    if (stillSince == null) {
                        stillSince = time; stillAltitude = altitudes.lastOrNull()?.second; stillAt = r.coordinate
                    }
                } else if (v >= tuning.wakeSpeed || state != State.STATIONARY) {
                    stillSince = null
                }
            }
            is SensorEvent.Altitude -> {
                vertical.addBarometer(event.reading.relativeAltitude, time, tuning.vertical)
                recordAltitude(time)
            }
            is SensorEvent.AbsoluteAltitude -> {
                val r = event.reading
                if (tuning.vertical.usesBarometer) vertical.addAbsolute(r.altitude, r.accuracy, time, tuning.maxAbsoluteAltitudeAccuracy)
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
            is SensorEvent.Motion, is SensorEvent.Imu -> Unit
        }
        update(time)
        val after = configuration
        return if (after != before) after else null
    }

    /** Höhe für Steigrate und Aufwachen merken. Nach einem Wechsel Barometer ↔ GPS beginnt der Verlauf neu. */
    private fun recordAltitude(time: Time) {
        if (vertical.modeChanges != seenModeChanges) {
            seenModeChanges = vertical.modeChanges
            altitudes.clear()
            if (stillSince != null) stillAltitude = null
        }
        val h = vertical.trendHeight(time) ?: return
        altitudes.add(time to h)
        altitudes.removeAll { time - it.first > tuning.keepAltitudes }
        val wakeChange = if (gpsMode) tuning.gpsWakeAltitudeChange else tuning.wakeAltitudeChange
        val base = stillAltitude
        if (state == State.STATIONARY && base != null && abs(h - base) >= wakeChange) wake(time)
        if (stillSince != null && stillAltitude == null) stillAltitude = h
    }

    private fun movedAway(r: com.greg.skitracker.core.sensors.LocationReading): Boolean {
        val at = stillAt ?: return false
        if (r.horizontalAccuracy < 0) return false
        return GeoMath.distance(at, r.coordinate) > max(tuning.wakeDistance, r.horizontalAccuracy)
    }

    private fun wake(time: Time) {
        stillSince = null
        stillAltitude = null
        stillAt = null
        set(State.MOVING, time)
    }

    private fun update(time: Time) {
        val since = stillSince
        if (plan.autoPause && since != null && time - since >= tuning.stationaryAfter && state != State.STATIONARY) {
            set(State.STATIONARY, time)
            return
        }
        if (state == State.STATIONARY) return
        if (state == State.LIFT) {
            val recent = climbRate(if (gpsMode) tuning.gpsLiftExitWindow else tuning.liftExitWindow)
            if (recent != null && recent < tuning.liftExitClimbRate) {
                set(State.MOVING, time)
                return
            }
        }
        val climbing = climbRate(if (gpsMode) tuning.gpsLiftWindow else tuning.liftWindow)?.let { it >= tuning.liftClimbRate } ?: false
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
        fun configuration(state: State, settings: PowerSettings): LocationConfiguration = settings.plan().configuration(state)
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
    /** Am Berg beendet Ruhe den Tag erst ab dieser Stunde: Nach der Hütte kommt noch die Talabfahrt (iOS 4.27). */
    val earliestHourOnMountain: Int = 19,
    /** So lange Stillstand (s) am Abend oder in der Nacht heißt: Der Tag wurde vergessen. Gilt auch bei ausgeschaltetem Auto-Stopp (iOS 4.37). */
    val forgottenDuration: Double = 4 * 3600.0,
    val eveningHour: Int = 18,
    val morningHour: Int = 6,
    val zone: ZoneId = ZoneId.systemDefault(),
) {
    enum class Reason { LEFT_RESORT, IDLE_IN_AFTERNOON, FORGOTTEN }

    /** Der Tag läuft noch, obwohl längst niemand mehr fährt. */
    fun isForgotten(now: Time, lastMovement: Time): Boolean {
        val hour = Instant.ofEpochSecond(now.toLong()).atZone(zone).hour
        return now - lastMovement >= forgottenDuration && (hour >= eveningHour || hour < morningHour)
    }

    /** [onMountain]: noch oben, also nicht im Ort ([ValleyLevel]). */
    fun shouldStop(now: Time, lastMovement: Time?, leftResortAt: Time?, onMountain: Boolean = false): Reason? {
        if (leftResortAt != null && now - leftResortAt >= outsideDuration) return Reason.LEFT_RESORT
        if (lastMovement != null && now - lastMovement >= idleDuration &&
            Instant.ofEpochSecond(now.toLong()).atZone(zone).hour >= (if (onMountain) earliestHourOnMountain else earliestHour)
        ) return Reason.IDLE_IN_AFTERNOON
        return null
    }
}

/** Ob man noch am Berg ist oder schon im Ort: verglichen mit der nächsten Talstation, denn Samnaun liegt rund 400 m höher als Ischgl. */
class ValleyLevel(val stations: List<Pair<GeoPoint, Double>>) {
    constructor(resort: com.greg.skitracker.core.domain.Resort) : this(
        com.greg.skitracker.core.routing.WayHome.Base.entries.flatMap { it.liftKeys }.mapNotNull { key ->
            resort.lifts.filter { it.groupKey == key }.mapNotNull { lift ->
                val p = lift.line.firstOrNull(); val e = lift.bottomElevation
                if (p != null && e != null) p to e else null
            }.minByOrNull { it.second }
        }
    )

    fun isOnMountain(p: GeoPoint, altitude: Double): Boolean {
        val nearest = stations.minByOrNull { GeoMath.distance(it.first, p) } ?: return false
        return altitude > nearest.second + MARGIN
    }

    companion object {
        /** So viel höher als die Talstation ist man am Berg, m. */
        const val MARGIN = 200.0
    }
}

/**
 * Gemessener Akkuverbrauch (Prozentpunkte pro Stunde), aus echten Tagen gemittelt. Schlüssel: Rohwert des Profils,
 * bei „Benutzerdefiniert“ je Plan („custom:<Fingerabdruck>“). Dazu die Rechenzeit der Fusion.
 */
@Serializable
data class BatteryStats(
    val entries: Map<String, Entry> = emptyMap(),
    val fusionSeconds: Double = 0.0,
    val fusionRuns: Int = 0,
) {
    @Serializable
    data class Entry(val hours: Double = 0.0, val percent: Double = 0.0) {
        val perHour: Double? get() = if (hours >= 0.25) percent / hours else null
    }

    /** Ein Messabschnitt: Akkustand vorher/nachher (0…1), Dauer in s. Laden wird ignoriert. */
    fun recording(key: String, start: Double, end: Double, duration: Double): BatteryStats {
        if (start < 0 || end < 0 || end > start || duration <= 60) return this
        val old = entries[key] ?: Entry()
        return copy(entries = entries + (key to Entry(old.hours + duration / 3600, old.percent + (start - end) * 100)))
    }

    fun recording(profile: PowerProfile, start: Double, end: Double, duration: Double): BatteryStats =
        recording(profile.raw, start, end, duration)

    fun perHour(profile: PowerProfile, plan: SensorPlan? = null): Double? = entries[key(profile, plan)]?.perHour

    fun recordingFusion(seconds: Double): BatteryStats =
        if (seconds <= 0) this else copy(fusionSeconds = fusionSeconds + seconds, fusionRuns = fusionRuns + 1)

    /** Mittlere Rechenzeit einer Fusion (s). */
    val averageFusionSeconds: Double? get() = if (fusionRuns > 0) fusionSeconds / fusionRuns else null

    companion object {
        fun key(profile: PowerProfile, plan: SensorPlan? = null): String =
            if (profile == PowerProfile.CUSTOM && plan != null) "custom:" + plan.fingerprint else profile.raw
    }
}
