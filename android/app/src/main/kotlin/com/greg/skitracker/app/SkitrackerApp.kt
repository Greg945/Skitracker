package com.greg.skitracker.app

import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import androidx.core.content.ContextCompat
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.ResortRegion
import com.greg.skitracker.core.replay.RawSensorRecorder
import com.greg.skitracker.core.replay.ReplaySensorSource
import com.greg.skitracker.core.safety.FallDetector
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.SensorSource
import com.greg.skitracker.core.session.BatteryMeter
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.weather.WeatherPoints
import com.greg.skitracker.infrastructure.AppAssets
import com.greg.skitracker.infrastructure.LiveAltitudeSource
import com.greg.skitracker.infrastructure.LiveLocationSource
import com.greg.skitracker.infrastructure.LiveMotionSource
import com.greg.skitracker.infrastructure.SettingsStore
import com.greg.skitracker.infrastructure.WeatherService
import com.greg.skitracker.services.AutoStart
import com.greg.skitracker.services.Notifications
import com.greg.skitracker.services.TrackingForegroundService
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.io.File

/** Einstieg der App: baut beim Start die [AppContainer] (wie `AppEnvironment.live` auf iOS). */
class SkitrackerApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
        Notifications.createChannels(this)
        container.launch()
    }
}

/** Kurzweg aus jeder Compose-Ansicht und jedem Dienst. */
val Context.container: AppContainer get() = (applicationContext as SkitrackerApp).container

/**
 * Steckt die Abhängigkeiten zusammen. Features bekommen alles hierüber, nie über direkte Initialisierung von
 * Infrastruktur. Live- und Replay-Quellen lassen sich so austauschen, ohne Features zu ändern.
 */
class AppContainer(val context: Context) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val assets = AppAssets(context)
    val settings = SettingsStore(context)

    /** Mitgelieferte Skigebiete (vorerst nur Ischgl). */
    val resorts: List<Resort>
    val resortError: String?

    init {
        val loaded = mutableListOf<Resort>()
        var error: String? = null
        for (id in assets.resortIDs()) {
            try { loaded += assets.loadResort(id) } catch (e: Exception) { error = e.message }
        }
        resorts = loaded
        resortError = error
    }

    val defaultResort: Resort? get() = resorts.firstOrNull()
    fun resort(id: String?): Resort? = id?.let { i -> resorts.firstOrNull { it.id == i } }
    val region: ResortRegion? = defaultResort?.let { ResortRegion.around(it.manifest) }

    val store = DayStore(
        File(context.filesDir, "store"),
        DayAnalyzer(resortFor = { points ->
            if (points.isEmpty()) null
            else points[points.size / 2].coordinate.let { mid -> resorts.firstOrNull { it.manifest.contains(mid) } }
        }),
    )

    val weather = WeatherService(defaultResort?.let { WeatherPoints.of(it) }, File(context.cacheDir, "weather.txt"))

    val tracking = TrackingSession(store, scope, { makeTrackingSources() })

    /** Die zuletzt erzeugte Replay-Quelle (für die Fortschrittsanzeige). */
    @Volatile var currentReplay: ReplaySensorSource? = null
        private set

    init {
        tracking.trackingMode = { if (settings.source.value.walkingTest) TrackingMode.WALKING_TEST else TrackingMode.SKI }
        tracking.powerSettings = { settings.power.value }
        tracking.automationSettings = { settings.automation.value }
        tracking.resortRegion = region
        tracking.fallDetector = FallDetector(liftBases = defaultResort?.lifts?.mapNotNull { it.line.firstOrNull() } ?: emptyList())
        tracking.onFall = { alert -> Notifications.fall(context, alert) }
        tracking.battery = AndroidBatteryMeter(context, settings)
        tracking.makeRecorder = {
            val s = settings.source.value
            if (s.replayFileName == null && s.recordRawData) {
                RawSensorRecorder(assets.replayDirectory, System.currentTimeMillis() / 1000.0)
            } else null
        }
        // Dienst beenden, wenn die Aufzeichnung (auch automatisch) endet.
        tracking.onStopped = { TrackingForegroundService.stop(context) }
    }

    /** Echte Sensoren. `motion`: Beschleunigung und Gyroskop dazu (Technik, Profil „Präzise“). */
    fun makeLiveSources(configuration: LocationConfiguration, motion: Boolean): List<SensorSource> {
        val list = mutableListOf<SensorSource>(LiveLocationSource(context, configuration), LiveAltitudeSource(context))
        if (motion) list += LiveMotionSource(context)
        return list
    }

    /** Quellen laut Einstellung: live oder ein Replay zum Ausprobieren. */
    fun makeTrackingSources(): List<SensorSource> {
        val s = settings.source.value
        val item = s.replayFileName?.let { name -> assets.replays().firstOrNull { it.name == name } }
        if (item == null) {
            currentReplay = null
            val power = settings.power.value
            return makeLiveSources(PowerPolicy.configuration(PowerPolicy.State.MOVING, power), power.usesMotionSensors)
        }
        val source = ReplaySensorSource(assets.loadReplay(item), speed = if (s.replaySpeed <= 0) 0.0 else s.replaySpeed)
        currentReplay = source
        return listOf(source)
    }

    /** Skitag starten: Vordergrunddienst, der die Aufzeichnung hält. */
    fun startDay() {
        TrackingForegroundService.start(context)
    }

    fun stopDay() {
        tracking.stop()
    }

    /** Beim Start der App: laufenden Tag fortsetzen, Auto-Start einrichten, Wetter laden. */
    fun launch() {
        if (store.activeDay() != null) TrackingForegroundService.start(context)
        AutoStart.refresh(context)
        scope.launch { weather.refresh() }
    }
}

/** Akkuverbrauch je Profil (wie `BatteryMeter.swift`); beim Laden wird nicht gemessen. */
class AndroidBatteryMeter(private val context: Context, private val settings: SettingsStore) : BatteryMeter {
    private var startLevel: Double? = null
    private var startTime: Double? = null

    private fun level(): Double? {
        val i: Intent = ContextCompat.registerReceiver(
            context, null, IntentFilter(Intent.ACTION_BATTERY_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED,
        ) ?: return null
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        val plugged = i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
        if (level < 0 || scale <= 0 || plugged != 0) return null
        return level.toDouble() / scale
    }

    private fun now() = System.currentTimeMillis() / 1000.0

    override fun begin() {
        startLevel = level()
        startTime = now()
    }

    override fun split(profile: PowerProfile) {
        end(profile)
        begin()
    }

    override fun end(profile: PowerProfile) {
        val s = startLevel
        val t = startTime
        startLevel = null
        startTime = null
        val e = level() ?: return
        if (s == null || t == null) return
        settings.updateBattery { it.recording(profile, s, e, now() - t) }
    }
}
