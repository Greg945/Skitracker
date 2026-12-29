package com.greg.skitracker.core.session

import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DownhillRides
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.analysis.LiveTechnique
import com.greg.skitracker.core.power.AutoStopRule
import com.greg.skitracker.core.power.AutomationSettings
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.PowerSettings
import com.greg.skitracker.core.power.ResortRegion
import com.greg.skitracker.core.replay.RawSensorRecorder
import com.greg.skitracker.core.safety.FallDetector
import com.greg.skitracker.core.sensors.LocationConfigurable
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.MotionPausable
import com.greg.skitracker.core.sensors.MotionConfigurable
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.SensorHub
import com.greg.skitracker.core.sensors.SensorSnapshot
import com.greg.skitracker.core.sensors.SensorSource
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.isDownhillRide
import com.greg.skitracker.core.tracking.SegmentDetector
import com.greg.skitracker.core.tracking.TrackData
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingMetrics
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.TrackingTuning
import com.greg.skitracker.core.tracking.VerticalTuning
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlin.math.roundToInt
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Misst den Akku während der Aufzeichnung (Plattform liefert die Werte). */
interface BatteryMeter {
    fun begin()
    /** [key]: `PowerSettings.batteryKey()` (Profil bzw. Plan), damit jede Einstellung ihre eigene Statistik hat. */
    fun split(key: String)
    fun end(key: String)
    /** Einmal pro Minute: Stand merken und vorhersagen, wie lange der Akku reicht. null beim Laden oder ohne genug Messung (iOS 4.35). */
    fun sample(key: String, now: Time): com.greg.skitracker.core.power.BatteryOutlook? = null
}

/**
 * Steuert die Aufzeichnung eines Skitags: Sensoren → Engine → Speicher, plus Live-Werte für die UI.
 * Gegenstück zu `TrackingService.swift`, aber ohne Android: Die App hängt nur einen Vordergrunddienst und
 * die echten Sensoren davor. Alle Zustandsänderungen laufen unter einer Sperre ([lock]).
 */
class TrackingSession(
    private val store: DayStore,
    private val scope: CoroutineScope,
    private val makeSources: suspend () -> List<SensorSource>,
    private val now: () -> Time = { System.currentTimeMillis() / 1000.0 },
) {
    enum class State { IDLE, STARTING, RECORDING }

    /** Gedrosselte Kopie aller Werte für die Anzeige. */
    data class Live(
        val state: State = State.IDLE,
        val metrics: TrackingMetrics = TrackingMetrics(),
        val lastAccuracy: Double? = null,
        /** Mittlere GPS-Genauigkeit (m), wenn der Empfang in der Fahrt schon länger schlecht ist; sonst null (iOS 4.70). */
        val poorReception: Double? = null,
        val activeDayID: String? = null,
        val sourceName: String = "",
        val errorMessage: String? = null,
        val resumedAfterRestart: Boolean = false,
        val segments: List<Segment> = emptyList(),
        val trackRevision: Int = 0,
        val powerState: PowerPolicy.State = PowerPolicy.State.MOVING,
        val locationConfiguration: LocationConfiguration = LocationConfiguration.balanced,
        val autoStopReason: AutoStopRule.Reason? = null,
        val sensors: SensorSnapshot = SensorSnapshot(),
        val mode: TrackingMode = TrackingMode.SKI,
        val technique: LiveTechnique = LiveTechnique(),
        val fallAlert: FallDetector.Alert? = null,
        /** Faktor der Live-Kurvenlage (Bahn-/Handy-Drehrate, 1 = noch keine fusionierte Abfahrt heute). */
        val liveBodyTurnRatio: Double = 1.0,
        /** Warum gerade gespart wird (null = gar nicht). */
        val savingReason: PowerSettings.AutoSave.Reason? = null,
        /** Wie lange der Akku noch reicht (jede Minute neu), null ohne genug Messung oder beim Laden. */
        val batteryOutlook: com.greg.skitracker.core.power.BatteryOutlook? = null,
        /** Im Lift: wie weit es noch bis zur Station ist, sonst null (iOS 4.20). */
        val liftStatus: com.greg.skitracker.core.tracking.LiftProgress.Status? = null,
        /** `Piste.groupKey`, auf der man gerade ist (alle paar Sekunden neu). */
        val currentPiste: String? = null,
    ) {
        val isRecording: Boolean get() = state == State.RECORDING
        /** Zu [segments], einmal gerechnet: Die Tafel fragt mehrmals je Zeichnen danach. */
        val summary: DaySummary by lazy(LazyThreadSafetyMode.PUBLICATION) { DaySummary(segments) }
        /** Höhenmeter bergab auf Ski: die Summe der Abfahrten bis jetzt, wie später im Verlauf (iOS 4.75). Ohne Gondel ins Tal, Auto und Skibus. */
        val skiDescent: Double get() = if (mode == TrackingMode.SKI && segments.isNotEmpty())
            summary.runs.sumOf { it.descent } else metrics.descent
        /** Höchsttempo für die Anzeige: das der schnellsten Abfahrt, damit neben der Abfahrt nicht ein Zehntel weniger für den Tag steht
         *  (der Tacho misst ungeglättet). Vor der ersten Abfahrt der Tacho. */
        val topSpeed: Double get() = summary.runs.maxOfOrNull { it.maxSpeed } ?: metrics.maxSpeed
        /** Was man gerade macht (letzter Abschnitt). Kurz nach dem Einsteigen gilt die Fahrt in der Erkennung noch als Gehen; folgt man einer
         *  Trasse bergauf, ist es der Lift (iOS 4.76). */
        val currentActivity: SegmentKind? get() = if (!isRecording) null else if (liftStatus != null) SegmentKind.LIFT else segments.lastOrNull()?.kind
    }

    private val lock = Any()
    private val _live = MutableStateFlow(Live())
    val live: StateFlow<Live> = _live.asStateFlow()

    // Einstellungen (von der App gesetzt)
    var trackingMode: () -> TrackingMode = { TrackingMode.SKI }
    /** Grund, warum ein Skitag gerade nicht beginnen kann (z. B. Standort abgelehnt), wie iOS 4.22. */
    @Volatile var startBlocker: () -> String? = { null }
    /** Ob das Barometer in der letzten Aufnahme nicht reagiert hat, und das neue Urteil am Ende einer Aufnahme. */
    var barometerSuspect: () -> Boolean = { false }
    /** Schalter „Barometer benutzen“; aus = Höhe nur aus dem GPS. */
    @Volatile var usesBarometer: () -> Boolean = { true }
    var onBarometerVerdict: ((works: Boolean) -> Unit)? = null
    var powerSettings: () -> PowerSettings = { PowerSettings.standard }
    var automationSettings: () -> AutomationSettings = { AutomationSettings() }
    var resortRegion: ResortRegion? = null
    /** Ereignis-Protokoll (GPS-Raten, Lücken, Neustarts): Bereich und Text (wie `RecordingLog` auf iOS). */
    @Volatile var log: (String, String) -> Unit = { _, _ -> }
    private var lastLogSummary = Double.NEGATIVE_INFINITY
    private var loggedAltitudeSource: com.greg.skitracker.core.tracking.AltitudeSource? = null
    /** Verworfene Tempo-Sprünge der laufenden Aufnahme. */
    val rejectedSpeedCount: Int get() = synchronized(lock) { engine.rejectedSpeedCount }
    /** Erkennt Talfahrten mit der Bahn, damit sie nicht als Abfahrt zählen. */
    @Volatile var downhillRides: DownhillRides? = null
    /** Lift bleibt unterwegs stehen: bleibt eine Fahrt (iOS 4.12). */
    @Volatile var liftStops: com.greg.skitracker.core.tracking.LiftStops? = null
    @Volatile var liftProgress: com.greg.skitracker.core.tracking.LiftProgress? = null
    private var liftStatus: com.greg.skitracker.core.tracking.LiftProgress.Status? = null
    @Volatile var pisteMatcher: com.greg.skitracker.core.matching.MapMatcher? = null
    private var currentPiste: String? = null
    var fallDetector = FallDetector()
    var onFall: ((FallDetector.Alert) -> Unit)? = null
    /** Weitergefahren, ohne zu antworten: Der Hinweis ist hinfällig. */
    var onFallCleared: (() -> Unit)? = null
    var onStopped: (() -> Unit)? = null
    @Volatile var valleyLevel: com.greg.skitracker.core.power.ValleyLevel? = null
    /** Der Skitag ist wohl vorbei, läuft aber noch, weil der Auto-Stopp aus ist (einmal je Tag). */
    var onForgottenStop: (() -> Unit)? = null
    /** Der Tag wurde von selbst beendet (Mitteilung). */
    var onAutoStop: ((AutoStopRule.Reason) -> Unit)? = null
    private var remindedToStop = false
    /** Ansage im Lift über die Abfahrt davor; null = ausgeschaltet, dann wird nichts gerechnet (iOS 4.31). */
    @Volatile var announceRun: () -> ((String) -> Unit)? = { null }
    private val announcementTuning = com.greg.skitracker.core.analysis.RunAnnouncement.Tuning()
    /** Wann im Lift als Nächstes nach einer Abfahrt zum Ansagen gesehen wird, und wie oft noch. */
    private var pendingAnnouncement: Pair<Time, Int>? = null
    private var announcedRun: Time? = null
    /** Eine Abfahrt ist sicher zu Ende (Anstehen, Lift, längere Pause), auch in der Tasche: Abschnitte ab dieser Abfahrt und alle Punkte (iOS 4.83).
     *  Läuft unter der Sperre: nur anstoßen. */
    @Volatile var onRunFinished: ((List<Segment>, List<TrackPoint>) -> Unit)? = null
    private var pendingFinish: Pair<Time, Int>? = null
    private var finishedRun: Time? = null
    var battery: BatteryMeter? = null
    var makeRecorder: () -> RawSensorRecorder? = { null }
    /** Fusion je Abfahrt; null = keine. */
    var fusion: FusionService? = null
    /** Akkustand (0…1, null beim Laden/unbekannt) und Stromsparmodus, für „Automatisch sparen“. */
    var deviceState: () -> Pair<Double?, Boolean> = { null to false }
    /** Alle paar Sekunden während der Aufzeichnung, auch im Hintergrund. Läuft unter der Sperre: nur anstoßen, nichts tun. */
    var onHeartbeat: (() -> Unit)? = null
    /** Nach dem Beenden eines Tages (z. B. „Maximal für heute“ zurücksetzen). */
    var onDayFinished: (() -> Unit)? = null

    /** Unsichtbar (App im Hintergrund) = keine UI-Updates, spart Akku. */
    @Volatile var isUIVisible = true
        set(value) {
            field = value
            if (value) synchronized(lock) { publish() }
        }

    // Arbeitszustand
    private var state = State.IDLE
    private var mode = TrackingMode.SKI
    private var engine = TrackingEngine()
    private var day: DayRecord? = null
    private var consumer: Job? = null
    private var policy = PowerPolicy()
    private var configurables: List<LocationConfigurable> = emptyList()
    private var pausables: List<MotionPausable> = emptyList()
    private var motionSources: List<MotionConfigurable> = emptyList()
    private var savingReason: PowerSettings.AutoSave.Reason? = null
    private var batteryOutlook: com.greg.skitracker.core.power.BatteryOutlook? = null
    private var lastBatterySample = Double.NEGATIVE_INFINITY
    private var lastAutoSaveCheck = Double.NEGATIVE_INFINITY
    /** GPS und Barometer des laufenden Tages im Speicher, damit die Fusion nach einer Abfahrt nicht die Datei lesen muss. */
    private var dayLocations = ArrayList<LocationReading>()
    private var dayAltitudes = ArrayList<AltitudeReading>()
    /** IMU-Pakete im Speicher, nur ohne Rohdatei (Replay), höchstens [MEMORY_IMU_LIMIT] Sekunden. */
    private val memoryImu = ArrayDeque<ImuBatch>()
    private val fusionTriggered = HashSet<Double>()
    private var dayPoints = ArrayList<TrackPoint>()
    private var segments: List<Segment> = emptyList()
    private var trackRevision = 0
    private var technique = LiveTechnique()
    private var sensors = SensorSnapshot()
    private var latestAccuracy: Double? = null
    private var reception = com.greg.skitracker.core.tracking.ReceptionMonitor()
    private var latestLocation: LocationReading? = null
    private var lastHeartbeat = 0.0
    private var lastFlush = 0.0
    private var lastPublish = 0.0
    private var lastDetection = 0.0
    private var sourceName = ""
    private var errorMessage: String? = null
    /** Das letzte Sichern ging schief (z. B. Speicher voll): diese Punkte fehlen noch auf der Platte. */
    private var saveFailed = false
    private var unsaved: List<TrackPoint> = emptyList()
    private var resumed = false
    private var autoStopReason: AutoStopRule.Reason? = null
    private var fallAlert: FallDetector.Alert? = null
        set(value) {
            if (value == null) fallRaised = null else if (value != field) fallRaised = now()
            field = value
            storeOpenFall()
        }

    /** Hier überlebt ein offener Hinweis den Neustart der App (JSON, null = löschen bzw. keiner). */
    @Volatile var saveOpenFall: ((String?) -> Unit)? = null
    @Volatile var loadOpenFall: (() -> String?)? = null

    private fun storeOpenFall() {
        val save = saveOpenFall ?: return
        val alert = fallAlert; val raised = fallRaised; val id = day?.id
        save(if (alert != null && raised != null && id != null)
            kotlinx.serialization.json.Json.encodeToString(FallDetector.OpenAlert.serializer(), FallDetector.OpenAlert(id, alert, raised)) else null)
    }

    /** Nach einem Neustart mitten am Tag: Wer liegt und nicht antwortet, darf nicht aus der Crew verschwinden. */
    private fun restoreOpenFall(dayID: String) {
        if (fallAlert != null) return
        val open = loadOpenFall?.invoke()?.let {
            runCatching { kotlinx.serialization.json.Json.decodeFromString(FallDetector.OpenAlert.serializer(), it) }.getOrNull() } ?: return
        if (open.dayID != dayID) return
        fallAlert = open.alert
        fallRaised = open.raised   // die Zeit zum Antworten läuft weiter, nicht von vorn
        storeOpenFall()
        log("STURZ", "Offener Hinweis nach Neustart wieder da")
    }
    private var fallRaised: Double? = null

    /** Sturz, auf den niemand geantwortet hat (für die Crew); null während man gerade wieder losfährt. */
    fun unansweredFall(): Double? = synchronized(lock) {
        val alert = fallAlert ?: return null
        val raised = fallRaised ?: return null
        if (now() - raised < FALL_ANSWER_TIME) return null
        // Gerade wieder in Fahrt: noch nichts melden, der Hinweis verschwindet gleich von selbst.
        latestLocation?.let { r ->
            if (fallDetector.isUsable(r) && (r.speed ?: 0.0) >= fallDetector.tuning.recoveredSpeed && now() - r.timestamp < 15) return null
        }
        alert.time
    }

    /** Ort und Zeit eines unbeantworteten Sturzes: Im Liegen kommen kaum noch Punkte, der Ort bleibt trotzdem sichtbar (iOS 4.42). */
    fun unansweredFallPlace(): Pair<com.greg.skitracker.core.domain.GeoPoint, Double>? = synchronized(lock) {
        val time = if (state == State.RECORDING) unansweredFall() else null
        val alert = fallAlert
        if (time != null && alert != null) alert.place(latestLocation) to time else null
    }
    private var recorder: RawSensorRecorder? = null
    private val autoStop = AutoStopRule()
    private var lastMovement: Time? = null
    private var leftResortAt: Time? = null
    private var lastAutoStopCheck = 0.0

    val isRecording: Boolean get() = synchronized(lock) { state == State.RECORDING }

    /** Letzter Standort der laufenden Aufzeichnung (ungedrosselt, auch im Hintergrund), für die Live-Crew. */
    fun latestLocation(): Pair<LocationReading, PowerPolicy.State>? = synchronized(lock) {
        if (state == State.RECORDING) latestLocation?.let { it to policy.state } else null
    }

    /** Rohdaten-Dateien der laufenden Aufnahme (dürfen nicht gelöscht werden). */
    val currentRawFiles: Set<java.io.File>
        get() = synchronized(lock) { recorder?.let { setOf(it.file.absoluteFile, it.imuFile.absoluteFile) } ?: emptySet() }

    /** Verhältnis Bahn-/Handy-Drehrate aus einer fusionierten Abfahrt des laufenden Tages übernehmen. */
    fun addBodyTurnRatio(ratio: Double, dayID: String) = synchronized(lock) {
        if (state != State.RECORDING || day?.id != dayID) return@synchronized
        engine.addBodyTurnRatio(ratio)
        publish()
    }

    /** Höhenmeter bergab bis jetzt, auch im Hintergrund frisch. */
    fun currentDescent(): Double = synchronized(lock) { engine.metrics.descent }

    /** Alle Punkte des laufenden Tages (Kopie, für die Karte). */
    fun livePoints(): List<TrackPoint> = synchronized(lock) { dayPoints.toList() }

    /** Wert für die Tempo-Mitteilung, auch im Hintergrund frisch (Tempo, Höchsttempo, Piste/Lift/Pause), plus Zeit der
     *  letzten Messung; null ohne Aufzeichnung. */
    fun paceValue(): Pair<com.greg.skitracker.core.tracking.LockScreenPace.Value, Double?>? = synchronized(lock) {
        if (state != State.RECORDING) return null
        val m = engine.metrics
        val speed = (m.currentSpeed * 3.6).roundToInt()
        val activity = when {
            policy.state == com.greg.skitracker.core.power.PowerPolicy.State.LIFT -> "lift"
            policy.state == com.greg.skitracker.core.power.PowerPolicy.State.STATIONARY || speed < 3 -> "pause"
            else -> "run"
        }
        com.greg.skitracker.core.tracking.LockScreenPace.Value(speed, (m.maxSpeed * 3.6).roundToInt(), activity == "run", activity) to latestLocation?.timestamp
    }

    /** Werte für den Anzeigemodus des Huawei Bands, auch im Hintergrund frisch; null ohne Aufzeichnung. [live]: echte Sensoren (die Zeiten
     *  eines Replays sagen nichts über das Alter). `place` ist hier der `groupKey`, den Titel kennt die App. */
    fun bandValues(live: Boolean = true): com.greg.skitracker.core.band.BandValues? = synchronized(lock) {
        if (state != State.RECORDING) return null
        val t = now()
        // Mit offener App hält publish() die Abschnitte aktuell
        if (t - lastDetection >= BAND_DETECTION_INTERVAL) refreshDetection(t)
        val m = engine.metrics
        val summary = DaySummary(segments)
        val isSki = mode == TrackingMode.SKI
        val lift = liftStatus
        val age = latestLocation?.let { t - it.timestamp }
        val activity = when {
            lift != null || policy.state == PowerPolicy.State.LIFT -> com.greg.skitracker.core.band.BandValues.Activity.LIFT
            age == null || live && policy.state == PowerPolicy.State.MOVING && age > com.greg.skitracker.core.band.BandValues.NO_GPS_AFTER ->
                com.greg.skitracker.core.band.BandValues.Activity.NO_GPS
            policy.state == PowerPolicy.State.STATIONARY || m.currentSpeed * 3.6 < 3 -> com.greg.skitracker.core.band.BandValues.Activity.PAUSE
            else -> com.greg.skitracker.core.band.BandValues.Activity.RUN
        }
        com.greg.skitracker.core.band.BandValues(
            activity, m.currentSpeed, summary.runs.maxOfOrNull { it.maxSpeed } ?: m.maxSpeed,
            distance = if (isSki) summary.runDistance else m.distance,
            descent = if (isSki) summary.runs.sumOf { it.descent } else m.descent,
            runs = summary.runs.size, run = summary.runs.lastOrNull(), altitude = m.currentAltitude,
            place = lift?.key ?: currentPiste, liftFraction = lift?.fraction, liftRemaining = lift?.remaining,
        )
    }

    /** Pisten der fertigen Abfahrten während der Aufnahme; die laufende bleibt offen (wie iOS). */
    suspend fun matchFinishedRuns(known: Map<Double, DayAnalyzer.FinishedRun>, resort: Resort): Map<Double, DayAnalyzer.FinishedRun> {
        val (points, segments) = synchronized(lock) {
            if (state != State.RECORDING) return known
            dayPoints.toList() to segments
        }
        return withContext(Dispatchers.Default) { DayAnalyzer.matchFinishedRuns(segments, known, points, resort) }
    }

    /** Wertet die laufende Aufnahme komplett aus (Abschnitte und Pisten), ohne etwas zu speichern. */
    suspend fun analyzeLiveDay(): TrackData? {
        val (points, analyzer) = synchronized(lock) {
            if (state != State.RECORDING || dayPoints.size < 2) return null
            dayPoints.toList() to store.analyzer(mode)
        }
        val result = withContext(Dispatchers.Default) { analyzer.analyze(points) }
        return TrackData(points, result.segments, result.resortID)
    }

    // Steuerung

    suspend fun start() {
        startBlocker()?.let { reason ->   // „Heute“ zeigt dazu einen eigenen Hinweis
            log("TAG", "nicht gestartet: $reason")
            return
        }
        val day = synchronized(lock) {
            if (state != State.IDLE) return
            state = State.STARTING
            errorMessage = null
            resumed = false
            autoStopReason = null
            remindedToStop = false
            pendingAnnouncement = null
            announcedRun = null
            pendingFinish = null
            finishedRun = null
            try {
                mode = trackingMode()
                engine = TrackingEngine(trackingTuning(mode))
                reception = com.greg.skitracker.core.tracking.ReceptionMonitor()
                dayPoints = ArrayList()
                segments = emptyList()
                technique = LiveTechnique()
                store.startDay(now(), mode = mode)
            } catch (e: Exception) {
                fail(e); return
            }
        }
        begin(day)
    }

    /** Offene Tage von früher abschließen, sonst liefe der alte Skitag heute weiter und zwei Tage würden zu einem (iOS 4.29). */
    private fun closeOldDays(now: Time) {
        for (day in store.allDays().filter { it.isActive }) {
            val points = store.storedPoints(day)
            if (!isOver(points.lastOrNull()?.timestamp ?: day.startDate, now)) continue
            log("TAG", "Skitag vom ${java.time.Instant.ofEpochSecond(day.startDate.toLong()).atZone(java.time.ZoneId.systemDefault()).toLocalDate()} nachträglich abgeschlossen, ${points.size} Punkte")
            runCatching {
                val last = points.lastOrNull()
                if (last != null) store.closeLeftover(day, last.timestamp) else store.delete(day)
            }.onFailure { errorMessage = it.message }
        }
    }

    /** Nach einem Neustart der App eine laufende Aufzeichnung fortsetzen. */
    suspend fun restoreIfNeeded(now: Time = now()) {
        val day = synchronized(lock) {
            if (state != State.IDLE) return
            closeOldDays(now)
            val d = store.activeDay() ?: return
            state = State.STARTING
            mode = d.mode
            engine = store.engine(d) ?: TrackingEngine(trackingTuning(mode))
            engine.barometerRestarted()
            dayPoints = ArrayList(store.points(d))
            technique = LiveTechnique.of(dayPoints, mode.trackingTuning.motion)
            resumed = true
            d
        }
        begin(day)
    }

    fun stop() = synchronized(lock) { stopLocked() }

    private fun trackingTuning(mode: TrackingMode): TrackingTuning =
        mode.trackingTuning.let { it.copy(vertical = it.vertical.copy(barometerSuspect = barometerSuspect())) }

    /** Speichert sofort (z. B. wenn die App in den Hintergrund geht). */
    fun flush() = synchronized(lock) { flushLocked() }

    fun settingsChanged() = synchronized(lock) { settingsChangedLocked() }

    private fun settingsChangedLocked() {
        if (state != State.RECORDING) return
        val new = effectiveSettings()
        val oldKey = policy.settings.batteryKey()
        if (new.batteryKey() != oldKey) battery?.split(oldKey)
        policy.settings = new
        applyBarometerSetting()
        applyConfiguration(policy.configuration)
        publish()
    }

    /** Gilt sofort, auch mitten im Skitag: Der Wechsel geht ohne Sprung in der Höhe (`VerticalEstimator`). */
    private fun applyBarometerSetting() {
        val uses = usesBarometer()
        engine.tuning = engine.tuning.copy(vertical = engine.tuning.vertical.copy(usesBarometer = uses))
        policy.tuning = policy.tuning.copy(vertical = policy.tuning.vertical.copy(usesBarometer = uses))
        sensors.verticalTuning = sensors.verticalTuning.copy(usesBarometer = uses)
    }

    fun dismissFall() = synchronized(lock) {
        fallAlert = null
        publish()
    }

    /** Für Tests und die Entwickler-Ansicht: einen Sturz-Hinweis vortäuschen. */
    fun simulateFall(alert: FallDetector.Alert) = synchronized(lock) {
        fallAlert = alert
        publish()
    }

    // Intern

    private suspend fun begin(day: DayRecord) {
        val sources = try {
            makeSources()
        } catch (e: Exception) {
            // Sonst setzt der nächste App-Start einen leeren Tag fort (iOS 4.22).
            runCatching { if (day.pointCount == 0) store.delete(day) }
            synchronized(lock) { fail(e) }
            return
        }
        synchronized(lock) {
            this.day = day
            sourceName = sources.joinToString(", ") { it.name }
            savingReason = null
            batteryOutlook = null
            lastBatterySample = Double.NEGATIVE_INFINITY
            lastAutoSaveCheck = Double.NEGATIVE_INFINITY
            checkAutoSave(force = true)
            val suspect = barometerSuspect()
            policy = PowerPolicy(effectiveSettings(), mode.powerTuning.let { it.copy(vertical = it.vertical.copy(barometerSuspect = suspect)) })
            configurables = sources.filterIsInstance<LocationConfigurable>()
            pausables = sources.filterIsInstance<MotionPausable>()
            motionSources = sources.filterIsInstance<MotionConfigurable>()
            applyConfiguration(policy.configuration)
            lastMovement = null
            leftResortAt = null
            latestLocation = null
            sensors = SensorSnapshot(verticalTuning = VerticalTuning.standard.copy(barometerSuspect = suspect))
            applyBarometerSetting()   // auch nach einem Neustart: der gespeicherte Zustand kennt nur den alten Schalter
            recorder?.close()
            recorder = runCatching { makeRecorder() }.getOrNull()
            recorder?.let { this.day = store.setRawReplayName(day, it.file.name) }
            dayLocations = ArrayList()
            dayAltitudes = ArrayList()
            memoryImu.clear()
            fusionTriggered.clear()
            battery?.begin()
            state = State.RECORDING
            unsaved = emptyList()
            saveFailed = false
            lastFlush = now()
            lastLogSummary = now()
            loggedAltitudeSource = null
            log("TAG", "${if (resumed) "nach Neustart fortgesetzt, ${dayPoints.size} Punkte" else "gestartet"} | ${mode.raw} | Profil ${policy.settings.activeProfile().name.lowercase()} | Barometer ${if (usesBarometer()) "an" else "aus"} | $sourceName")
            lastDetection = 0.0
            if (resumed) restoreOpenFall(day.id)
            publish()
            val flow = SensorHub(sources).events()
            consumer = scope.launch {
                flow.collect { event -> synchronized(lock) { if (state == State.RECORDING) handle(event) } }
                // Quelle zu Ende (z. B. Replay fertig): Tag abschließen.
                synchronized(lock) { if (state == State.RECORDING) stopLocked() }
            }
        }
    }

    private fun stopLocked() {
        if (state == State.IDLE) return
        logSummary()
        log("TAG", "beendet (${mode.raw})")
        battery?.end(policy.settings.batteryKey())
        consumer?.cancel()
        consumer = null
        val imuFiles = recorder?.let { listOf(it.imuFile) } ?: emptyList()
        recorder?.close()
        recorder = null
        engine.verticalEstimator.barometerWorks(VerticalTuning.standard)?.let { works -> onBarometerVerdict?.invoke(works) }
        day?.let {
            var finished: DayRecord? = null
            try {
                finished = store.finish(it, engine, unsaved + engine.drainPoints(), now())
            } catch (e: Exception) {
                errorMessage = e.message
            }
            // Fusion am Tagesende (oder die letzte Abfahrt bei „nach jeder Abfahrt“)
            val plan = policy.plan
            val f = fusion
            if (finished != null && f != null && plan.fusionEnabled &&
                (plan.fusion == SensorPlan.FusionTiming.AFTER_RUN || plan.fusion == SensorPlan.FusionTiming.DAY_END)
            ) {
                val source = FusionService.Source.Memory(dayLocations.toList(), dayAltitudes.toList(), memoryImu.toList(), imuFiles)
                f.enqueueDay(finished, source = if (resumed) null else source)
            }
        }
        dayLocations = ArrayList()
        dayAltitudes = ArrayList()
        memoryImu.clear()
        day = null
        dayPoints = ArrayList()
        segments = emptyList()
        technique = LiveTechnique()
        state = State.IDLE
        publish()
        onStopped?.invoke()
        onDayFinished?.invoke()
    }

    private fun flushLocked() {
        val d = day ?: return
        if (state != State.RECORDING) return
        lastFlush = now()   // auch nach einem Fehler: sonst käme der nächste Versuch mit jedem Messwert
        val points = unsaved + engine.drainPoints()
        try {
            day = store.append(points, engine, d)
            unsaved = emptyList()
            if (saveFailed) { log("TAG", "Sichern klappt wieder"); errorMessage = null }
            saveFailed = false
        } catch (e: Exception) {
            // Die Punkte bleiben vorgemerkt und gehen mit dem nächsten Sichern mit (iOS 4.48).
            unsaved = points
            if (!saveFailed) log("TAG", "Sichern fehlgeschlagen: ${e.message}")
            saveFailed = true
            errorMessage = "Der Skitag lässt sich gerade nicht sichern (${e.message}). Es wird weiter versucht."
        }
        runCatching { recorder?.flush() }
    }

    /** Abschnitte bis jetzt, mit Talfahrten (wie `detectSegments` auf iOS). */
    fun detectSegments(): List<Segment> = DayAnalyzer.liveSegments(dayPoints, mode.segmentTuning, downhillRides, liftStops)

    private fun applyConfiguration(c: LocationConfiguration) {
        if (state == State.RECORDING && configurables.firstOrNull()?.configuration != c) {
            log("GPS", "${c.accuracy.name.lowercase()}, Mindestabstand ${c.distanceFilter.toInt()} m (Zustand ${policy.state.name.lowercase()})")
        }
        for (source in configurables) source.configuration = c
        engine.gpsDistanceFilter = c.distanceFilter
        updateMotionPause()
    }

    /** Bewegungssensoren laut Plan: Rate und Rohdaten, und nur dort aktiv, wo der Plan es will. */
    private fun updateMotionPause() {
        val plan = policy.plan
        for (source in motionSources) if (source.motionLevel != plan.motion) source.motionLevel = plan.motion
        val paused = !policy.motionActive
        for (source in pausables) if (source.isPaused != paused) source.isPaused = paused
    }

    private var lastPowerState = PowerPolicy.State.MOVING

    private fun handle(event: SensorEvent) {
        sensors.record(event)
        when (event) {
            is SensorEvent.Location -> {
                val last = dayLocations.lastOrNull()?.timestamp
                if (last != null && policy.state == PowerPolicy.State.MOVING && event.reading.timestamp - last >= LOG_GAP) {
                    log("GPS", "Lücke ${(event.reading.timestamp - last).toInt()} s in Fahrt, danach ±${event.reading.horizontalAccuracy.toInt()} m")
                }
                dayLocations.add(event.reading)
            }
            is SensorEvent.Altitude -> dayAltitudes.add(event.reading)
            is SensorEvent.Imu -> if (recorder == null) {
                memoryImu.addLast(event.batch)
                if (event.batch.timestamp - memoryImu.first().timestamp > MEMORY_IMU_LIMIT) memoryImu.removeFirst()
            }
            else -> {}
        }
        val motionWasActive = policy.motionActive
        policy.process(event)?.let { applyConfiguration(it) }
        if (policy.motionActive != motionWasActive) updateMotionPause()
        if (lastPowerState != policy.state) {
            val wasMoving = lastPowerState == PowerPolicy.State.MOVING
            lastPowerState = policy.state
            updateMotionPause()
            if (wasMoving && policy.state == PowerPolicy.State.LIFT) fuseFinishedRun(event.timestamp)
            pendingAnnouncement = if (policy.state == PowerPolicy.State.LIFT && mode == TrackingMode.SKI)
                (event.timestamp + announcementTuning.delay) to announcementTuning.tries else null
            // Beim Umsteigen vom Anstehen in den Lift bleibt die Frage offen, erst in Fahrt verfällt sie.
            pendingFinish = if (policy.state != PowerPolicy.State.MOVING && mode == TrackingMode.SKI) (event.timestamp + FINISH_DELAY) to FINISH_TRIES else null
        }
        checkAnnouncement(event.timestamp)
        checkFinishedRun(event.timestamp)
        engine.process(event)?.let { point ->
            dayPoints.add(point)
            technique = technique.adding(point, mode.trackingTuning.motion)
            if (point.speed >= mode.movementSpeed) lastMovement = point.timestamp
            val region = resortRegion
            if (mode.usesSkiSafetyRules && region != null) {
                if (region.contains(point.coordinate)) leftResortAt = null
                else if (leftResortAt == null) leftResortAt = point.timestamp
            }
        }
        recorder?.record(event)
        engine.metrics.altitudeSource?.let { source ->
            if (source != loggedAltitudeSource) {
                log("HOEHE", "Quelle ${if (source == com.greg.skitracker.core.tracking.AltitudeSource.GPS) "GPS" else "Barometer"}" +
                    (engine.metrics.barometerSlope?.let { String.format(java.util.Locale.US, ", k = %.2f", it) } ?: ""))
                loggedAltitudeSource = source
            }
        }
        if (now() - lastLogSummary >= LOG_INTERVAL) logSummary()
        if (event is SensorEvent.Motion) fallDetector.noteMotion(event.reading)
        if (event is SensorEvent.Location) {
            latestAccuracy = event.reading.horizontalAccuracy
            noteReception(event.reading)
            latestLocation = event.reading
            fallAlert?.let { alert ->
                if (fallDetector.hasRecovered(alert, event.reading)) {
                    log("STURZ", "Hinweis zurückgenommen: wieder in Fahrt")
                    fallAlert = null
                    onFallCleared?.invoke()
                }
            }
        }
        if (mode.usesSkiSafetyRules && automationSettings().fallHint) checkFall(event)?.let { alert ->
            log("STURZ", "Hinweis: aus ${(alert.speedBefore * 3.6).toInt()} km/h abrupt angehalten")
            fallAlert = alert
            onFall?.invoke(alert)
        }
        if (checkAutoStop(event.timestamp)) return
        checkAutoSave()
        val t = now()
        if (t - lastHeartbeat >= HEARTBEAT_INTERVAL) {
            lastHeartbeat = t
            onHeartbeat?.invoke()
        }
        if (t - lastFlush >= FLUSH_INTERVAL || engine.pendingPointCount >= FLUSH_POINT_LIMIT) flushLocked()
        if (isUIVisible && t - lastPublish >= 0.1) publish()
    }

    /** Einstellungen mit „Automatisch sparen“. */
    private fun effectiveSettings(): PowerSettings {
        val s = powerSettings()
        return if (savingReason != null) s.saving() else s
    }

    /** Einmal pro Minute vorhersagen, wie lange der Akku reicht. */
    private fun sampleBattery() {
        val t = now()
        val meter = battery ?: return
        if (t - lastBatterySample < AUTO_SAVE_INTERVAL) return
        lastBatterySample = t
        batteryOutlook = meter.sample(policy.settings.batteryKey(), t)
    }

    /**
     * Höchstens einmal pro Minute Akku und Stromsparmodus prüfen. Wegen wenig Akku bleibt es bis zum Ende des Tages
     * beim Sparen; der Stromsparmodus gilt, solange er an ist.
     */
    private fun checkAutoSave(force: Boolean = false) {
        sampleBattery()
        val settings = powerSettings()
        if (!settings.autoSave.isEnabled) {
            if (savingReason != null) { savingReason = null; settingsChangedLocked() }
            return
        }
        val t = now()
        if (!force && t - lastAutoSaveCheck < AUTO_SAVE_INTERVAL) return
        lastAutoSaveCheck = t
        val (battery, lowPower) = deviceState()
        var reason = settings.autoSave.reason(battery, lowPower)
        if (savingReason is PowerSettings.AutoSave.Reason.LowBattery && reason == null) reason = savingReason
        if (reason == savingReason) return
        log("AKKU", "Automatisch sparen: ${reason ?: "aus"}")
        savingReason = reason
        settingsChangedLocked()
    }

    /** Stand der Aufnahme in einer Protokoll-Zeile. */
    private fun logSummary() {
        lastLogSummary = now()
        val m = engine.metrics
        val (battery, lowPower) = deviceState()
        log("AKKU", "Akku ${battery?.let { "${(it * 100).toInt()} %" } ?: "–"}${if (lowPower) ", Energiesparmodus" else ""} | " +
            "${m.pointCount} Punkte, ${m.rejectedCount} Orte und ${engine.rejectedSpeedCount} Tempowerte verworfen | ±${latestAccuracy?.toInt() ?: -1} m")
    }

    /** Im Lift: die gerade beendete Abfahrt fusionieren (Plan „nach jeder Abfahrt“). */
    private fun fuseFinishedRun(time: Time) {
        val plan = policy.plan
        val f = fusion ?: return
        val d = day ?: return
        if (!plan.fusionEnabled || plan.fusion != SensorPlan.FusionTiming.AFTER_RUN) return
        val run = detectSegments().lastOrNull { it.kind == SegmentKind.RUN && it.end < time } ?: return
        if (!fusionTriggered.add(run.start)) return
        recorder?.flush()
        val from = run.start - 60
        f.fuseRun(
            run.start, run.end, d.id,
            FusionService.Source.Memory(
                dayLocations.filter { it.timestamp >= from }, dayAltitudes.filter { it.timestamp >= from },
                memoryImu.filter { it.timestamp >= from }, recorder?.let { listOf(it.imuFile) } ?: emptyList(),
            ),
        )
    }

    private fun checkAnnouncement(time: Time) {
        val pending = pendingAnnouncement ?: return
        if (time < pending.first) return
        pendingAnnouncement = null
        val announce = announceRun() ?: return
        val run = com.greg.skitracker.core.analysis.RunAnnouncement.latest(detectSegments(), announcementTuning)
        if (run == null) {
            if (pending.second > 1) pendingAnnouncement = (time + announcementTuning.delay) to pending.second - 1
            return
        }
        if (run.start == announcedRun) return
        announcedRun = run.start
        announce(run.text)
    }

    /** Alle 20 s nachsehen, bis die Abfahrt fest zu Ende ist, höchstens 4 Minuten je Halt. */
    private fun checkFinishedRun(time: Time) {
        val pending = pendingFinish ?: return
        if (time < pending.first) return
        pendingFinish = null
        val callback = onRunFinished ?: return
        val segments = detectSegments()
        val index = com.greg.skitracker.core.crew.RatingPrompt.finishedRun(segments)
        if (index == null || segments[index].start == finishedRun) {
            if (pending.second > 1) pendingFinish = (time + FINISH_DELAY) to pending.second - 1
            return
        }
        finishedRun = segments[index].start
        callback(segments.drop(index), dayPoints.toList())
    }

    private fun isOnMountain(): Boolean {
        val level = valleyLevel ?: return false
        if (mode != TrackingMode.SKI) return false
        val p = dayPoints.lastOrNull() ?: return false
        return level.isOnMountain(p.coordinate, engine.metrics.currentAltitude ?: p.altitude)
    }

    private fun checkFall(event: SensorEvent): FallDetector.Alert? = when (event) {
        is SensorEvent.Location -> fallDetector.process(event.reading)
        is SensorEvent.Altitude -> fallDetector.process(event.reading)
        else -> null
    }

    private fun noteReception(r: LocationReading) {
        val wasPoor = reception.poorAccuracy != null
        // Absichtlich grob eingestelltes GPS ist kein schlechter Empfang
        reception.add(r.horizontalAccuracy, r.timestamp,
            isRiding = policy.state == PowerPolicy.State.MOVING && policy.configuration.accuracy != LocationConfiguration.Accuracy.HUNDRED_METERS)
        val poor = reception.poorAccuracy
        if (wasPoor != (poor != null)) log("GPS", poor?.let { "Empfang anhaltend schlecht, im Mittel ±${it.toInt()} m" } ?: "Empfang wieder gut")
    }

    /** Höchstens einmal pro Minute (Sensorzeit) prüfen, ob der Tag automatisch enden soll. */
    private fun checkAutoStop(time: Time): Boolean {
        if (time - lastAutoStopCheck < 60) return false
        lastAutoStopCheck = time
        if (!mayEndAutomatically(fallRaised, now())) return false
        // Ohne Bewegung seit dem (Neu-)Start zählt die Ruhe ab jetzt, nicht ab Tagesbeginn: Sonst endet der Tag nach einem Neustart sofort (iOS 4.30).
        if (lastMovement == null) lastMovement = time
        val moved = lastMovement
        val reason = if (moved != null && autoStop.isForgotten(time, moved)) AutoStopRule.Reason.FORGOTTEN else {
            val r = autoStop.shouldStop(time, lastMovement, leftResortAt, isOnMountain()) ?: return false
            if (!automationSettings().autoStop) {
                // Nicht eingeschaltet: nur einmal erinnern
                if (!remindedToStop) { remindedToStop = true; onForgottenStop?.invoke() }
                return false
            }
            r
        }
        log("TAG", "Auto-Stopp: ${reason.name}")
        onAutoStop?.invoke(reason)
        stopLocked()
        autoStopReason = reason
        publish()
        return true
    }

    /** Abschnitte, Lift und Piste bis jetzt neu bestimmen. */
    private fun refreshDetection(t: Time) {
        segments = detectSegments()
        liftStatus = if (mode == TrackingMode.SKI) liftProgress?.status(dayPoints, segments) else null
        currentPiste = if (mode == TrackingMode.SKI && liftStatus == null) pisteMatcher?.currentPiste(dayPoints, segments) else null
        lastDetection = t
        trackRevision++
    }

    private fun publish() {
        val t = now()
        lastPublish = t
        if (state == State.RECORDING && t - lastDetection >= DETECTION_INTERVAL) refreshDetection(t)
        if (state != State.RECORDING) liftStatus = null
        _live.value = Live(
            state = state, metrics = engine.metrics.copy(), lastAccuracy = latestAccuracy,
            poorReception = reception.poorAccuracy.takeIf { state == State.RECORDING },
            activeDayID = if (state == State.RECORDING) day?.id else null, sourceName = sourceName,
            errorMessage = errorMessage, resumedAfterRestart = resumed, segments = segments,
            trackRevision = trackRevision, powerState = policy.state,
            locationConfiguration = policy.configuration, autoStopReason = autoStopReason,
            sensors = sensors.snapshot(), mode = mode, technique = technique, fallAlert = fallAlert,
            liveBodyTurnRatio = engine.bodyTurnRatio, savingReason = savingReason, batteryOutlook = batteryOutlook, liftStatus = liftStatus,
            currentPiste = currentPiste.takeIf { state == State.RECORDING },
        )
    }

    private fun fail(e: Exception) {
        errorMessage = e.message ?: e.toString()
        recorder?.close()
        recorder = null
        state = State.IDLE
        publish()
    }

    companion object {
        /** Ein unbeantworteter Sturz hält den Skitag offen, denn mit ihm endete auch die Position für die Crew (iOS 4.41). Höchstens
         *  so lange, s: Danach war es wohl ein übersehener Fehlalarm. */
        const val FALL_KEEPS_RECORDING = 12 * 3600.0

        fun mayEndAutomatically(fallRaised: Time?, now: Time): Boolean = fallRaised == null || now - fallRaised >= FALL_KEEPS_RECORDING

        /** So lange nach dem letzten Punkt geht ein Skitag auch über Mitternacht weiter, s. */
        const val RESUME_OVERNIGHT = 2 * 3600.0

        /** Ob ein offener Tag nicht mehr von heute ist, z. B. weil gestern der Akku leer war. */
        fun isOver(lastPoint: Time, now: Time, zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): Boolean {
            fun date(t: Time) = java.time.Instant.ofEpochSecond(t.toLong()).atZone(zone).toLocalDate()
            return date(lastPoint) != date(now) && now - lastPoint > RESUME_OVERNIGHT
        }
        /** So lange darf man auf „Alles in Ordnung?“ antworten, bevor die Crew davon erfährt, s. */
        const val FALL_ANSWER_TIME = 90.0
        /** Live-Erkennung höchstens so oft, s. */
        const val DETECTION_INTERVAL = 3.0
        /** Dasselbe für das Band am Handgelenk, solange die App im Hintergrund ist, s (spart Akku). */
        const val BAND_DETECTION_INTERVAL = 10.0
        /** Nach dem Anhalten so oft (s) nachsehen, ob die Abfahrt zu Ende ist, und wie oft höchstens. */
        const val FINISH_DELAY = 20.0
        const val FINISH_TRIES = 12
        /** Speichern spätestens nach so vielen Sekunden bzw. Punkten. */
        const val FLUSH_INTERVAL = 30.0
        const val FLUSH_POINT_LIMIT = 300
        const val HEARTBEAT_INTERVAL = 3.0
        /** Kurzer Stand ins Protokoll höchstens so oft, s; GPS-Lücken in Fahrt ab [LOG_GAP] s. */
        const val LOG_INTERVAL = 600.0
        const val LOG_GAP = 15.0
        const val AUTO_SAVE_INTERVAL = 60.0
        const val MEMORY_IMU_LIMIT = 30 * 60.0
    }
}
