package com.greg.skitracker.core.session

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
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.SensorHub
import com.greg.skitracker.core.sensors.SensorSnapshot
import com.greg.skitracker.core.sensors.SensorSource
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.SegmentDetector
import com.greg.skitracker.core.tracking.TrackData
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingMetrics
import com.greg.skitracker.core.tracking.TrackingMode
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Misst den Akku während der Aufzeichnung (Plattform liefert die Werte). */
interface BatteryMeter {
    fun begin()
    fun split(profile: PowerProfile)
    fun end(profile: PowerProfile)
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
    ) {
        val isRecording: Boolean get() = state == State.RECORDING
        val summary: DaySummary get() = DaySummary(segments)
        /** Was man gerade macht (letzter Abschnitt). */
        val currentActivity: SegmentKind? get() = if (isRecording) segments.lastOrNull()?.kind else null
    }

    private val lock = Any()
    private val _live = MutableStateFlow(Live())
    val live: StateFlow<Live> = _live.asStateFlow()

    // Einstellungen (von der App gesetzt)
    var trackingMode: () -> TrackingMode = { TrackingMode.SKI }
    var powerSettings: () -> PowerSettings = { PowerSettings.standard }
    var automationSettings: () -> AutomationSettings = { AutomationSettings() }
    var resortRegion: ResortRegion? = null
    var fallDetector = FallDetector()
    var onFall: ((FallDetector.Alert) -> Unit)? = null
    var onStopped: (() -> Unit)? = null
    var battery: BatteryMeter? = null
    var makeRecorder: () -> RawSensorRecorder? = { null }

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
    private var dayPoints = ArrayList<TrackPoint>()
    private var segments: List<Segment> = emptyList()
    private var trackRevision = 0
    private var technique = LiveTechnique()
    private var sensors = SensorSnapshot()
    private var latestAccuracy: Double? = null
    private var lastFlush = 0.0
    private var lastPublish = 0.0
    private var lastDetection = 0.0
    private var sourceName = ""
    private var errorMessage: String? = null
    private var resumed = false
    private var autoStopReason: AutoStopRule.Reason? = null
    private var fallAlert: FallDetector.Alert? = null
    private var recorder: RawSensorRecorder? = null
    private val autoStop = AutoStopRule()
    private var lastMovement: Time? = null
    private var leftResortAt: Time? = null
    private var lastAutoStopCheck = 0.0

    val isRecording: Boolean get() = synchronized(lock) { state == State.RECORDING }

    /** Alle Punkte des laufenden Tages (Kopie, für die Karte). */
    fun livePoints(): List<TrackPoint> = synchronized(lock) { dayPoints.toList() }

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
        val day = synchronized(lock) {
            if (state != State.IDLE) return
            state = State.STARTING
            errorMessage = null
            resumed = false
            autoStopReason = null
            try {
                mode = trackingMode()
                engine = TrackingEngine(mode.trackingTuning)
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

    /** Nach einem Neustart der App eine laufende Aufzeichnung fortsetzen. */
    suspend fun restoreIfNeeded() {
        val day = synchronized(lock) {
            if (state != State.IDLE) return
            val d = store.activeDay() ?: return
            state = State.STARTING
            mode = d.mode
            engine = store.engine(d) ?: TrackingEngine(mode.trackingTuning)
            dayPoints = ArrayList(store.points(d))
            technique = LiveTechnique.of(dayPoints, mode.trackingTuning.motion)
            resumed = true
            d
        }
        begin(day)
    }

    fun stop() = synchronized(lock) { stopLocked() }

    /** Speichert sofort (z. B. wenn die App in den Hintergrund geht). */
    fun flush() = synchronized(lock) { flushLocked() }

    fun settingsChanged() = synchronized(lock) {
        if (state != State.RECORDING) return@synchronized
        val new = powerSettings()
        if (new.profile != policy.settings.profile) battery?.split(policy.settings.profile)
        policy.settings = new
        applyConfiguration(policy.configuration)
        publish()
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
            synchronized(lock) { fail(e) }
            return
        }
        synchronized(lock) {
            this.day = day
            sourceName = sources.joinToString(", ") { it.name }
            policy = PowerPolicy(powerSettings(), mode.powerTuning)
            configurables = sources.filterIsInstance<LocationConfigurable>()
            pausables = sources.filterIsInstance<MotionPausable>()
            applyConfiguration(policy.configuration)
            lastMovement = null
            leftResortAt = null
            sensors = SensorSnapshot()
            recorder?.close()
            recorder = runCatching { makeRecorder() }.getOrNull()
            battery?.begin()
            state = State.RECORDING
            lastFlush = now()
            lastDetection = 0.0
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
        battery?.end(policy.settings.profile)
        consumer?.cancel()
        consumer = null
        recorder?.close()
        recorder = null
        day?.let {
            try {
                store.finish(it, engine, engine.drainPoints(), now())
            } catch (e: Exception) {
                errorMessage = e.message
            }
        }
        day = null
        dayPoints = ArrayList()
        segments = emptyList()
        technique = LiveTechnique()
        state = State.IDLE
        publish()
        onStopped?.invoke()
    }

    private fun flushLocked() {
        val d = day ?: return
        if (state != State.RECORDING) return
        try {
            day = store.append(engine.drainPoints(), engine, d)
            recorder?.flush()
            lastFlush = now()
        } catch (e: Exception) {
            errorMessage = e.message
        }
    }

    private fun applyConfiguration(c: LocationConfiguration) {
        for (source in configurables) source.configuration = c
        updateMotionPause()
    }

    /** Bewegungssensoren nur in Bewegung; im Profil „Präzise“ immer (Sturz-Hinweis). */
    private fun updateMotionPause() {
        val paused = policy.state != PowerPolicy.State.MOVING && policy.settings.profile != PowerProfile.PRECISE
        for (source in pausables) if (source.isPaused != paused) source.isPaused = paused
    }

    private var lastPowerState = PowerPolicy.State.MOVING

    private fun handle(event: SensorEvent) {
        sensors.record(event)
        policy.process(event)?.let { applyConfiguration(it) }
        if (lastPowerState != policy.state) {
            lastPowerState = policy.state
            updateMotionPause()
        }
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
        if (event is SensorEvent.Motion) fallDetector.noteMotion(event.reading)
        if (event is SensorEvent.Location) {
            latestAccuracy = event.reading.horizontalAccuracy
            if (mode.usesSkiSafetyRules && automationSettings().fallHint) {
                fallDetector.process(event.reading)?.let { alert ->
                    fallAlert = alert
                    onFall?.invoke(alert)
                }
            }
        }
        if (checkAutoStop(event.timestamp)) return
        val t = now()
        if (t - lastFlush >= FLUSH_INTERVAL || engine.pendingPointCount >= FLUSH_POINT_LIMIT) flushLocked()
        if (isUIVisible && t - lastPublish >= 0.1) publish()
    }

    /** Höchstens einmal pro Minute (Sensorzeit) prüfen, ob der Tag automatisch enden soll. */
    private fun checkAutoStop(time: Time): Boolean {
        if (!automationSettings().autoStop || time - lastAutoStopCheck < 60) return false
        lastAutoStopCheck = time
        val reason = autoStop.shouldStop(time, lastMovement ?: day?.startDate, leftResortAt) ?: return false
        stopLocked()
        autoStopReason = reason
        publish()
        return true
    }

    private fun publish() {
        val t = now()
        lastPublish = t
        if (state == State.RECORDING && t - lastDetection >= DETECTION_INTERVAL) {
            segments = SegmentDetector.detect(dayPoints, mode.segmentTuning)
            lastDetection = t
            trackRevision++
        }
        _live.value = Live(
            state = state, metrics = engine.metrics.copy(), lastAccuracy = latestAccuracy,
            activeDayID = if (state == State.RECORDING) day?.id else null, sourceName = sourceName,
            errorMessage = errorMessage, resumedAfterRestart = resumed, segments = segments,
            trackRevision = trackRevision, powerState = policy.state,
            locationConfiguration = policy.configuration, autoStopReason = autoStopReason,
            sensors = sensors.copy(), mode = mode, technique = technique, fallAlert = fallAlert,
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
        /** Live-Erkennung höchstens so oft, s. */
        const val DETECTION_INTERVAL = 3.0
        /** Speichern spätestens nach so vielen Sekunden bzw. Punkten. */
        const val FLUSH_INTERVAL = 30.0
        const val FLUSH_POINT_LIMIT = 300
    }
}
