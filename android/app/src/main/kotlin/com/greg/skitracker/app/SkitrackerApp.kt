package com.greg.skitracker.app

import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.BitmapFactory
import android.os.BatteryManager
import android.os.PowerManager
import androidx.core.content.ContextCompat
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.ResortRegion
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.geo.TerrainTiles
import com.greg.skitracker.core.replay.RawDataStore
import com.greg.skitracker.core.session.FusionService
import com.greg.skitracker.core.crew.CrewLive
import com.greg.skitracker.core.crew.CrewStore
import com.greg.skitracker.core.crew.RatingStore
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.core.routing.WayHome
import com.greg.skitracker.core.status.ResortStatusService
import com.greg.skitracker.core.status.WayHomeService
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.infrastructure.VoiceGuide
import com.greg.skitracker.core.routing.SkiNetwork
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
import com.greg.skitracker.core.sun.SunService
import com.greg.skitracker.infrastructure.AppAssets
import com.greg.skitracker.infrastructure.CrewLocation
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
import kotlinx.coroutines.withContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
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

    /** Ort in Worten und Pistenrettung für den Notfall (ohne Netz). */
    val emergencyLocator: com.greg.skitracker.core.safety.EmergencyLocator? by lazy { defaultResort?.let { com.greg.skitracker.core.safety.EmergencyLocator(it) } }
    fun resort(id: String?): Resort? = id?.let { i -> resorts.firstOrNull { it.id == i } }
    val region: ResortRegion? = defaultResort?.let { ResortRegion.around(it.manifest) }
    /** Auto-Start-Zonen: Talstationen und Drehkreuze am Berg (iOS 4.15). */
    val autoStartZones: List<ResortRegion> by lazy { defaultResort?.let { com.greg.skitracker.core.power.AutoStartRule.zones(it) }.orEmpty() }

    val store = DayStore(
        File(context.filesDir, "store"),
        DayAnalyzer(resortFor = { points ->
            if (points.isEmpty()) null
            else points[points.size / 2].coordinate.let { mid -> resorts.firstOrNull { it.manifest.contains(mid) } }
        }, terrain = com.greg.skitracker.core.geo.ElevationModel { lat, lon -> terrain(null)?.elevation(lat, lon) }),
    )

    /** Fertig gerechnete Summen und Bestwerte aus [store], damit „Verlauf“ beim Öffnen sofort gefüllt ist. */
    val dayValues = com.greg.skitracker.core.store.DayValueCache()

    val weather = WeatherService(defaultResort?.let { WeatherPoints.of(it) }, File(context.cacheDir, "weather.txt"))

    /** Fusion je Abfahrt (Rohdaten aus dem Ordner „Replays“). */
    /** Ob dieses Handy ein Barometer hat (sonst ist der Schalter „Barometer benutzen“ sinnlos). */
    val hasBarometer: Boolean by lazy {
        (context.getSystemService(android.content.Context.SENSOR_SERVICE) as android.hardware.SensorManager)
            .getDefaultSensor(android.hardware.Sensor.TYPE_PRESSURE) != null
    }
    val fusion = FusionService(store, assets.replayDirectory, scope)
    val rawData = RawDataStore(assets.replayDirectory)

    /** Band-Test: Bewegungsdaten eines Huawei Band aus „Gadgetbridge IMU“ auf diesem Handy. */
    val band = com.greg.skitracker.core.band.BandLink(scope, log = { recordingLog.add("BAND", it) })

    /** Huawei Band am Handgelenk: zeigt die Live-Werte und schickt Tasten zurück. */
    val bandDisplay by lazy { com.greg.skitracker.infrastructure.BandDisplayService(context, this) }

    /** Snowboard-Kurs auf dem Band: Animationen als Zifferblatt. */
    val bandCourse by lazy { com.greg.skitracker.infrastructure.BandCourseService(context, this) }

    /** Band-Test an und echte Sensoren (ein Replay hat kein Band). */
    val usesBand: Boolean get() = settings.source.value.let { it.bandTest && it.replayFileName == null }

    /** Akku-Profil der Aufzeichnung. Der Band-Test braucht 100 Hz ohne Pause im Lift, sonst fehlt der Vergleich. */
    fun recordingPower(chosen: com.greg.skitracker.core.power.PowerSettings = settings.power.value): com.greg.skitracker.core.power.PowerSettings = chosen.let {
        if (usesBand) it.copy(profile = PowerProfile.PRECISE, autoSave = com.greg.skitracker.core.power.PowerSettings.AutoSave()) else it
    }

    /** Testfeature: KI-Technikanalyse mit Video. */
    val coach by lazy { com.greg.skitracker.infrastructure.CoachService(this) }

    /** Tab und Unter-Seiten (Bildschirme öffnen einander, z. B. „Route starten“ springt zu Heute). */
    val router = AppRouter()

    /** Dein Profil für die Freunde und der Beispielfreund. */
    val crew = CrewStore(File(context.filesDir, "crew.json"), scope)

    /** Dein Profilbild. */
    val profilePhoto = com.greg.skitracker.infrastructure.ProfilePhoto(context, File(context.filesDir, "profile-photo.jpg"), scope)

    /** Deine Pisten-Bewertungen. */
    val ratings = RatingStore(File(context.filesDir, "ratings.json"))

    /** Fotos der Skitage. */
    val dayPhotos = com.greg.skitracker.core.store.DayPhotos(store.root)

    /** Deine besten Zeiten je Piste, für den Vergleich mit Freunden. */
    val pisteTimes = com.greg.skitracker.core.store.PisteTimeStore(File(context.filesDir, "piste-times.json"))
    /** Messstellen der Pisten im Skigebiet. */
    val course by lazy { defaultResort?.let { com.greg.skitracker.core.crew.PisteTime.Course(it) } }

    /** Freunde und ihre Live-Positionen über den eigenen Server. */
    val crewLive = CrewLive(File(context.filesDir, "crew-live.json"), scope).also { live ->
        live.ownRatings = {
            val times = if (crew.state.value.sharesStats) pisteTimes.times.value else emptyMap()
            if (times.isEmpty()) ratings.shared
            else (ratings.shared ?: com.greg.skitracker.core.crew.RatingBook()).copy(times = times).shared(System.currentTimeMillis() / 1000.0)
        }
        live.ownPhoto = { if (crew.state.value.sharesPhoto) profilePhoto.forFriends() else null }
        profilePhoto.onChanged = { live.profileChanged() }
        crew.onPhotoChanged = { live.profileChanged() }
        ratings.onChanged = { live.ratingsChanged(); ratingPrompt.ratingsChanged() }
    }

    private val navPrefs = context.getSharedPreferences("navigation", Context.MODE_PRIVATE)

    /** Fragt gleich nach der Abfahrt nach Sternen (Tafel und Mitteilung). */
    val ratingPrompt: com.greg.skitracker.core.crew.RatingPromptService = com.greg.skitracker.core.crew.RatingPromptService(
        navPrefs.getBoolean("ratingAfterRun", true),
        saveReminds = { on -> navPrefs.edit().putBoolean("ratingAfterRun", on).apply() },
    ).also { p ->
        p.rated = { ratings.book.ratings.keys }
        p.notify = { key, followUp ->
            // Bei offener App stehen die Sterne auf der Tafel; ein Replay soll niemanden stören.
            val piste = defaultResort?.pisteForGroup(key)
            if (piste != null && (followUp || !tracking.isUIVisible) && settings.source.value.replayFileName == null) Notifications.rate(context, piste, silent = followUp)
        }
        p.withdraw = { Notifications.clearRate(context) }
    }

    /** Navigation auf der Piste (offline). */
    val navigation = NavigationService(
        scope,
        navPrefs.getString("ability", null)?.let { a -> SkiNetwork.Ability.entries.firstOrNull { it.name == a } } ?: SkiNetwork.Ability.INTERMEDIATE,
        saveAbility = { a -> navPrefs.edit().putString("ability", a.name).apply() },
        initialSpeaks = navPrefs.getBoolean("voice", true),
        saveSpeaks = { on -> navPrefs.edit().putBoolean("voice", on).apply() },
        initialRecent = navPrefs.getString("recent", null)?.split('\n')?.filter { it.isNotEmpty() }.orEmpty(),
        saveRecent = { keys -> navPrefs.edit().putString("recent", keys.joinToString("\n")).apply() },
    )

    /** Ereignis-Protokoll der Aufzeichnung, eine Datei pro Tag in den App-Dateien („Protokolle“). */
    val recordingLog = com.greg.skitracker.core.log.RecordingLog(java.io.File(context.getExternalFilesDir(null) ?: context.filesDir, "Protokolle"))

    val tracking = TrackingSession(store, scope, { makeTrackingSources() }).also { t ->
        t.log = { tag, text -> recordingLog.add(tag, text) }
    }

    /** Offene Lifte und Pisten, Lawinenstufe (nur auf Nachfrage geladen). */
    val resortStatus = ResortStatusService(defaultResort?.let { assets.liftHours(it.id) }, File(context.cacheDir, "resort-status.json"))

    /** Hütten, WCs und Pistenrettung des Skigebiets. */
    val places: List<ResortPlace> by lazy { defaultResort?.let { assets.places(it.id) } ?: emptyList() }

    /** Stimmung, Zeiten und Speisekarten zu den Hütten in [places], nach deren ID. */
    val restaurants: Map<String, com.greg.skitracker.core.domain.ResortRestaurant> by lazy { defaultResort?.let { r -> assets.restaurants(r.id).associateBy { it.id } } ?: emptyMap() }

    private val homePrefs = context.getSharedPreferences("wayhome", Context.MODE_PRIVATE)

    /** „Spätestens 15:20 los“. */
    val wayHome = WayHomeService(
        WayHome.Base.fromRaw(homePrefs.getString("base", null)) ?: WayHome.Base.ISCHGL,
        homePrefs.getBoolean("remind", true),
        save = { base, remind -> homePrefs.edit().putString("base", base.raw).putBoolean("remind", remind).apply() },
        notify = { title, text -> Notifications.wayHome(context, title, text) },
    )

    private val voice = VoiceGuide(context)

    /** Im Lift die Abfahrt davor ansagen (Standard aus: Niemand soll in der Gondel überrascht werden, iOS 4.31). */
    var announcesRuns: Boolean
        get() = navPrefs.getBoolean("runVoice", false)
        set(value) { navPrefs.edit().putBoolean("runVoice", value).apply(); if (!value) voice.stop() }

    /** Neue Version auf GitHub. */
    val updates = com.greg.skitracker.infrastructure.UpdateService(context)

    /** Sichert nach jedem Skitag in „Downloads/Skitracker“. */
    val autoBackup = com.greg.skitracker.infrastructure.AutoBackupService(context, store) { ratings.book }

    /** Heimweg starten: zur schnellsten Talstation im Ort, nie nur zu einer Mittelstation. */
    suspend fun startWayHome(from: GeoPoint): Boolean {
        val resort = defaultResort ?: return false
        val stations = WayHome.valleyStations(wayHome.base, resort).map { NavigationService.Place(it, wayHome.base.title) }
        val (goal, route) = navigation.nearest(stations, from, resort) ?: return false
        navigation.start(route, goal, from)
        return true
    }

    /** Heimweg neu rechnen (höchstens einmal pro Minute, siehe [WayHomeService]). */
    suspend fun updateWayHome(location: GeoPoint?) {
        val resort = defaultResort ?: return
        val net = runCatching { navigation.prepare(resort) }.getOrNull()
        wayHome.update(location, resort, net, navigation.state.value.ability, resortStatus.status.value, resortStatus.hours, recording = tracking.live.value.isRecording)
    }

    @Volatile private var lastPocketTick = 0.0

    /** Während der Aufzeichnung, auch in der Tasche: Navi mit Ansagen und Heimweg-Erinnerung. */
    private fun pocketTick() {
        val t = System.currentTimeMillis() / 1000.0
        if (t - lastPocketTick < 3) return
        lastPocketTick = t
        ratingPrompt.update(tracking.currentDescent())
        scope.launch {
            val location = tracking.latestLocation()?.first?.coordinate ?: return@launch
            if (navigation.state.value.isActive) navigation.update(location)
            updateWayHome(location)
        }
    }

    /** Die zuletzt erzeugte Replay-Quelle (für die Fortschrittsanzeige). */
    @Volatile var currentReplay: ReplaySensorSource? = null
        private set

    init {
        tracking.isUIVisible = false   // erst die MainActivity macht sichtbar; nach einem Neustart des Dienstes gibt es keine
        tracking.trackingMode = { if (settings.source.value.walkingTest) TrackingMode.WALKING_TEST else TrackingMode.SKI }
        tracking.powerSettings = { recordingPower() }
        // Replays bringen ihr eigenes Barometer mit und sagen nichts über dieses Handy
        tracking.usesBarometer = { settings.source.value.usesBarometer }
        fusion.usesBarometer = { settings.source.value.usesBarometer }
        tracking.barometerSuspect = { settings.source.value.let { it.replayFileName == null && it.barometerSuspect } }
        tracking.onBarometerVerdict = { works ->
            if (settings.source.value.replayFileName == null) settings.updateSource { it.copy(barometerSuspect = !works) }
        }
        tracking.automationSettings = { settings.automation.value }
        tracking.resortRegion = region
        tracking.downhillRides = defaultResort?.let { com.greg.skitracker.core.tracking.DownhillRides(it.lifts) }
        tracking.pisteMatcher = defaultResort?.let { com.greg.skitracker.core.matching.MapMatcher.livePistes(it) }
        tracking.liftStops = defaultResort?.let { com.greg.skitracker.core.tracking.LiftStops(it.lifts) }
        navigation.isOnLift = { tracking.live.value.let { it.isRecording && it.powerState == com.greg.skitracker.core.power.PowerPolicy.State.LIFT } }
        tracking.liftProgress = defaultResort?.let { com.greg.skitracker.core.tracking.LiftProgress(it.lifts) }
        // Ein Replay braucht keinen Standort (iOS 4.22)
        tracking.startBlocker = {
            val denied = androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.ACCESS_FINE_LOCATION) != android.content.pm.PackageManager.PERMISSION_GRANTED &&
                androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.ACCESS_COARSE_LOCATION) != android.content.pm.PackageManager.PERMISSION_GRANTED
            if (settings.source.value.replayFileName == null && denied) "Ohne Standort kann kein Skitag beginnen. Erlaube ihn in den Android-Einstellungen." else null
        }
        tracking.fallDetector = FallDetector(liftBases = defaultResort?.lifts?.mapNotNull { it.line.firstOrNull() } ?: emptyList())
        tracking.onFall = { alert -> Notifications.fall(context, alert) }
        val fallPrefs = context.getSharedPreferences("safety", Context.MODE_PRIVATE)
        tracking.saveOpenFall = { json -> fallPrefs.edit().putString("openFall", json).apply() }
        tracking.loadOpenFall = { fallPrefs.getString("openFall", null) }
        tracking.onFallCleared = { Notifications.clearFall(context) }
        tracking.valleyLevel = defaultResort?.let { com.greg.skitracker.core.power.ValleyLevel(it) }
        tracking.onForgottenStop = { if (settings.source.value.replayFileName == null) Notifications.stillRunning(context) }
        tracking.onAutoStop = { reason -> if (settings.source.value.replayFileName == null) Notifications.autoStop(context, reason) }
        navigation.closedGroups = { resortStatus.closedGroups }
        crewLive.onSynced = { waiting -> coach.friendsSynced(waiting) }
        crewLive.onFriendFall = { friend, time -> Notifications.friendFall(context, friend.name, time) }
        navigation.speak = { text -> voice.say(text) }
        navigation.speakAfter = { text -> voice.say(text, interrupts = false) }
        navigation.stopSpeaking = { voice.stop() }
        navigation.closingRisk = { route, along, goalKey ->
            com.greg.skitracker.core.routing.RouteTimetable.today(
                route, along, goalKey, System.currentTimeMillis() / 1000.0, resortStatus.hours, resortStatus.status.value,
            )?.risk
        }
        tracking.announceRun = { if (announcesRuns) navigation::announce else null }
        tracking.battery = AndroidBatteryMeter(context, settings)
        tracking.makeRecorder = {
            val s = settings.source.value
            // Mit gespeicherten IMU-Rohdaten (Technik, Maximal) immer mitschreiben: die Fusion braucht GPS mit
            // Kurs und Genauigkeiten aus der Rohdatei, nicht nur die Trackpunkte.
            val raw = s.recordRawData || recordingPower().plan().motion.storesRaw
            if (s.replayFileName == null && raw && (freeStorage() ?: Long.MAX_VALUE) >= com.greg.skitracker.core.store.StorageSpace.CRITICAL) {
                RawSensorRecorder(assets.replayDirectory, System.currentTimeMillis() / 1000.0).also { r ->
                    if (usesBand) band.startRecording(File(r.file.parentFile, "${r.file.nameWithoutExtension}.${com.greg.skitracker.core.band.BandFile.FILE_EXTENSION}"))
                }
            } else null
        }
        tracking.onRunFinished = { segments, points ->
            defaultResort?.let { resort -> scope.launch { if (tracking.isRecording) ratingPrompt.runFinished(segments, points, tracking.currentDescent(), resort) } }
        }
        tracking.fusion = fusion
        tracking.deviceState = { deviceState() }
        tracking.onDayFinished = {
            com.greg.skitracker.services.RecordingGuard.end(context)
            ratingPrompt.reset()
            settings.updatePower { it.copy(maximumForDay = null) }
            scope.launch { autoBackup.run() }
        }
        fusion.onComputed = { seconds -> settings.updateBattery { it.recordingFusion(seconds) } }
        fusion.onFused = { dayID, run -> run.quality.bodyTurnRatio?.let { tracking.addBodyTurnRatio(it, dayID) } }
        fusion.terrainFor = { id -> terrain(id) }
        fusion.canRun = { !isHot() }
        // Dienst beenden, wenn die Aufzeichnung (auch automatisch) endet.
        tracking.onStopped = { band.stopRecording(); TrackingForegroundService.stop(context) }
    }

    /** Hinweis, wenn am Handy kaum noch Platz ist (wie iOS 4.48), geprüft beim Öffnen der App. */
    val storageWarning = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)

    fun checkStorage() { storageWarning.value = com.greg.skitracker.core.store.StorageSpace.warning(freeStorage()) }

    fun freeStorage(): Long? = runCatching { context.filesDir.usableSpace }.getOrNull()?.takeIf { it > 0 }

    /** Eigener Standort für die Freunde. */
    val crewLocation = CrewLocation(context, crew, crewLive, tracking) { settings.source.value.replayFileName != null }.also {
        val crewTick = tracking.onHeartbeat
        tracking.onHeartbeat = {
            crewTick?.invoke(); pocketTick()
            if (settings.source.value.replayFileName == null) com.greg.skitracker.services.RecordingGuard.pulse(context)
        }
    }

    /** Echte Sensoren. `motion`: Bewegungssensoren laut Plan (Rate, Rohdaten). */
    fun makeLiveSources(configuration: LocationConfiguration, motion: SensorPlan.MotionLevel): List<SensorSource> {
        val list = mutableListOf<SensorSource>(LiveLocationSource(context, configuration), LiveAltitudeSource(context))
        if (motion != SensorPlan.MotionLevel.OFF) list += LiveMotionSource(context, motion)
        return list
    }


    private val terrains = HashMap<String, TerrainTiles?>()

    /** Sonne und Schatten auf den Pisten. */
    val sun: SunService by lazy {
        SunService(defaultResort, scope, settings.source.value.mapSun, onToggle = { on -> settings.updateSource { it.copy(mapSun = on) } }) {
            terrain(null)
        }
    }

    /** Höhenmodell (PMTiles, WebP-Kacheln) eines Skigebiets, falls mitgeliefert. */
    fun terrain(resortID: String?): TerrainTiles? = synchronized(terrains) {
        val id = resortID ?: defaultResort?.id ?: return null
        terrains.getOrPut(id) { assets.terrainData(id)?.let { d -> runCatching { TerrainTiles(d, ::decodeTerrainImage) }.getOrNull() } }
    }

    private fun decodeTerrainImage(bytes: ByteArray): TerrainTiles.Image? {
        val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        val px = IntArray(bmp.width * bmp.height)
        bmp.getPixels(px, 0, bmp.width, 0, 0, bmp.width, bmp.height)
        for (i in px.indices) px[i] = px[i] and 0xFFFFFF
        return TerrainTiles.Image(bmp.width, bmp.height, px).also { bmp.recycle() }
    }

    /** Akkustand (null beim Laden) und Stromsparmodus. */
    fun deviceState(): Pair<Double?, Boolean> {
        val i: Intent? = ContextCompat.registerReceiver(
            context, null, IntentFilter(Intent.ACTION_BATTERY_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val level = i?.let {
            val l = it.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val sc = it.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
            if (l < 0 || sc <= 0 || it.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0) null else l.toDouble() / sc
        }
        return level to pm.isPowerSaveMode
    }

    /** Thermischer Zustand „ernst“ oder schlimmer: keine Fusion. */
    fun isHot(): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return android.os.Build.VERSION.SDK_INT >= 29 && pm.currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE
    }

    /** Quellen laut Einstellung: live oder ein Replay zum Ausprobieren. */
    fun makeTrackingSources(): List<SensorSource> {
        val s = settings.source.value
        val item = s.replayFileName?.let { name -> assets.replays().firstOrNull { it.name == name } }
        if (item == null) {
            currentReplay = null
            val power = recordingPower()
            return makeLiveSources(PowerPolicy.configuration(PowerPolicy.State.MOVING, power), power.plan().motion)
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

    /** „Skitag beenden“ läuft: Die Sensoren sind schon aus, der Tag wird noch ausgewertet. */
    val isFinishing = kotlinx.coroutines.flow.MutableStateFlow(false)

    /** Beendet den Skitag neben dem Hauptthread, damit die Oberfläche dabei nicht stehen bleibt; [onDone] läuft danach auf dem Hauptthread. */
    fun finishDay(onDone: () -> Unit = {}) {
        if (!isFinishing.compareAndSet(expect = false, update = true)) return
        scope.launch(kotlinx.coroutines.Dispatchers.Main) {
            try {
                kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { tracking.stop() }
            } finally { isFinishing.value = false }
            onDone()
        }
    }

    /** Beim Start der App: laufenden Tag fortsetzen, Auto-Start einrichten, Wetter laden. */
    fun launch() {
        recordingLog.add("APP", "App gestartet, Version ${AppVersion.display}, Android ${android.os.Build.VERSION.RELEASE}, ${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}")
        logExitReasons()
        if (store.activeDay() != null) TrackingForegroundService.start(context)
        else com.greg.skitracker.services.RecordingGuard.end(context)   // Rest einer beendeten Sitzung (wie iOS 4.32)
        AutoStart.refresh(context)
        scope.launch { weather.refresh() }
        scope.launch { updates.check(recording = store.activeDay() != null) }
        if (store.activeDay() == null) scope.launch(kotlinx.coroutines.Dispatchers.Default) {
            val refreshed = store.refreshOutdatedDays()
            if (refreshed > 0) recordingLog.add("APP", "$refreshed gespeicherte Tage mit der neuen Erkennung ausgewertet")
        }
        scope.launch { cleanRawData() }
        // Navigationsnetz und Beispielfreund im Hintergrund vorbereiten (offline).
        defaultResort?.let { r -> scope.launch { runCatching { crew.prepareDemo(navigation.prepare(r), r) } } }
        // Eigene Werte für das Profil bei den Freunden: nach dem Start und bei jeder Änderung der Skitage (Ende, Korrektur, Löschen).
        scope.launch {
            store.days.map { days -> days.filter { !it.isActive }.map { Triple(it.id, it.segmentsVersion, it.edits) } }
                .distinctUntilChanged().collectLatest { delay(1500); runCatching { refreshCrewStats() } }
        }
    }

    /** Warum Android die App zuletzt beendet hat (Gegenstück zu den Berichten von iOS), einmal je Ereignis ins Protokoll. */
    private fun logExitReasons() {
        if (android.os.Build.VERSION.SDK_INT < 30) return
        val prefs = context.getSharedPreferences("developer", Context.MODE_PRIVATE)
        val seen = prefs.getLong("exitSeen", 0)
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val exits = runCatching { am.getHistoricalProcessExitReasons(context.packageName, 0, 10) }.getOrNull() ?: return
        val fresh = exits.filter { it.timestamp > seen }.sortedBy { it.timestamp }
        for (e in fresh) {
            val reason = when (e.reason) {
                android.app.ApplicationExitInfo.REASON_LOW_MEMORY -> "Speicher knapp"
                android.app.ApplicationExitInfo.REASON_CRASH, android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "Absturz"
                android.app.ApplicationExitInfo.REASON_ANR -> "hängt (ANR)"
                android.app.ApplicationExitInfo.REASON_USER_REQUESTED -> "vom Nutzer beendet"
                android.app.ApplicationExitInfo.REASON_USER_STOPPED -> "vom Nutzer gestoppt"
                android.app.ApplicationExitInfo.REASON_EXIT_SELF -> "selbst beendet"
                android.app.ApplicationExitInfo.REASON_SIGNALED -> "vom System beendet (Signal)"
                android.app.ApplicationExitInfo.REASON_OTHER -> "vom System beendet (z. B. Akku-Optimierung)"
                else -> "Grund ${e.reason}"
            }
            val at = java.time.Instant.ofEpochMilli(e.timestamp).atZone(java.time.ZoneId.systemDefault()).toLocalTime().withNano(0)
            recordingLog.add("SYSTEM", "Zuletzt beendet um $at: $reason${e.description?.let { " ($it)" } ?: ""}, Wichtigkeit ${e.importance}")
        }
        fresh.lastOrNull()?.let { prefs.edit().putLong("exitSeen", it.timestamp).apply() }
    }

    /** Eigene Werte neu zusammenzählen: neuester Winter und heute (wie `refreshCrewStats` auf iOS). */
    suspend fun refreshCrewStats() = withContext(Dispatchers.Default) {
        val all = store.allDays().filter { !it.isActive && it.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI }
        val overall = com.greg.skitracker.core.store.SeasonTotals.compute(store, defaultResort)
        val now = System.currentTimeMillis() / 1000.0
        val winter = com.greg.skitracker.core.analysis.SkiSeason.all(all.map { it.startDate }).maxOrNull()
            ?: com.greg.skitracker.core.analysis.SkiSeason.containing(now)
        val days = all.filter { com.greg.skitracker.core.analysis.SkiSeason.containing(it.startDate) == winter }
        val totals = if (days.size == all.size) overall
            else com.greg.skitracker.core.store.SeasonTotals.compute(store, defaultResort) { com.greg.skitracker.core.analysis.SkiSeason.containing(it.startDate) == winter }
        val technique = com.greg.skitracker.core.analysis.TechniqueTotals.compute(store, days)
        val todayKey = com.greg.skitracker.core.crew.CrewStats.Day.key(now)
        val today = days.filter { com.greg.skitracker.core.crew.CrewStats.Day.key(it.startDate) == todayKey }
        val s = com.greg.skitracker.core.crew.CrewStats(
            winter = winter.startYear,
            days = days.map { com.greg.skitracker.core.crew.CrewStats.Day.key(it.startDate) }.toSet().size,
            runs = totals.runs, descent = kotlin.math.round(totals.descent), distance = kotlin.math.round(totals.distance),
            topSpeed = kotlin.math.round((totals.records.entry(com.greg.skitracker.core.analysis.RecordBook.Entry.Kind.TOP_SPEED)?.value ?: 0.0) * 100) / 100,
            pistes = overall.collection?.items?.count { it.driven } ?: 0,
            pisteTotal = overall.collection?.items?.size ?: 0,
            longestAirtime = technique.longestJump?.let { kotlin.math.round(it.value * 10) / 10 },
            maxLean = technique.deepestLean?.let { kotlin.math.round(it.value) },
            today = if (today.isEmpty()) null else com.greg.skitracker.core.crew.CrewStats.Day.of(
                now, today.sumOf { it.runCount }, today.sumOf { it.descent }, today.maxOf { it.maxSpeed },
            ),
        )
        crew.setStats(s)
        defaultResort?.let { if (pisteTimes.refresh(store, it)) crewLive.ratingsChanged() }
    }
}

/** App kommt in den Vordergrund: bei „Fusion nur beim Laden“ fehlende Abfahrten nachrechnen. */
fun AppContainer.appBecameActive() {
    // Hat jemand einen Clip geschickt oder wartet noch einer? Nur mit Freunden, sonst geht nichts ins Netz.
    if (crewLive.state.value.hasFriends) coach.exchangeClips()
    // „Heute“ bleibt offen liegen: Ohne das bliebe der Stand der Lifte der vom ersten Öffnen (höchstens alle 15 min).
    if (router.tab == AppTab.Today || navigation.state.value.isActive) scope.launch { resortStatus.refresh() }
    val plan = settings.power.value.plan()
    if (!plan.fusionEnabled || plan.fusion != SensorPlan.FusionTiming.WHILE_CHARGING || tracking.isRecording) return
    if (deviceState().first != null) return   // nicht am Strom
    scope.launch { fusion.fusePendingWhileCharging(store.allDays().take(10)) }
}

/** Alte IMU-Rohdaten laut Plan löschen (`SensorPlan.keepRawDays`). */
private fun AppContainer.cleanRawData() {
    val days = settings.power.value.plan().keepRawDays ?: return
    // Aufnahmen mit Band bleiben, bis man sie im Band-Test löscht: Ohne die Handydaten sind sie wertlos.
    val withBand = assets.replayDirectory.listFiles().orEmpty().filter { it.extension == com.greg.skitracker.core.band.BandFile.FILE_EXTENSION }
        .map { File(it.parentFile, "${it.nameWithoutExtension}.${com.greg.skitracker.core.sensors.ImuFileCodec.FILE_EXTENSION}").absoluteFile }
    rawData.removeImu(days, keeping = tracking.currentRawFiles + withBand)
}

/** Akkuverbrauch je Profil (wie `BatteryMeter.swift`); beim Laden wird nicht gemessen. */
class AndroidBatteryMeter(private val context: Context, private val settings: SettingsStore) : BatteryMeter {
    private var startLevel: Double? = null
    private var startTime: Double? = null
    /** Letzter Stand ohne Ladekabel. */
    private var last: Pair<Double, Double>? = null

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
        last = startLevel?.let { it to now() }
    }

    /** Laden unterwegs (Powerbank) beendet den Messabschnitt, sonst sähe der Tag viel zu sparsam aus (wie iOS 4.35). */
    override fun sample(key: String, now: Double): com.greg.skitracker.core.power.BatteryOutlook? {
        val level = level()
        if (level == null) {
            val s = startLevel; val t = startTime; val l = last
            if (s != null && t != null && l != null) settings.updateBattery { it.recording(key, s, l.first, l.second - t) }
            startLevel = null; startTime = null; last = null
            return null
        }
        if (startLevel == null || level > (last?.first ?: 1.0) + 0.001) begin()
        last = level to now
        val s = startLevel ?: return null
        val t = startTime ?: return null
        return com.greg.skitracker.core.power.BatteryOutlook.make(level, (s - level) * 100, (now - t) / 3600, settings.battery.value.entries[key], now)
    }

    override fun split(key: String) {
        end(key)
        begin()
    }

    override fun end(key: String) {
        val s = startLevel
        val t = startTime
        startLevel = null
        startTime = null
        last = null
        val e = level() ?: return
        if (s == null || t == null) return
        settings.updateBattery { it.recording(key, s, e, now() - t) }
    }
}
