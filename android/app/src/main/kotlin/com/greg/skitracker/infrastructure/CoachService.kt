package com.greg.skitracker.infrastructure

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import com.greg.skitracker.app.AppContainer
import com.greg.skitracker.core.analysis.TurnReport
import com.greg.skitracker.core.analysis.TurnSegmentation
import com.greg.skitracker.core.band.BandAnalyzer
import com.greg.skitracker.core.band.BandFile
import com.greg.skitracker.core.band.BandSignals
import com.greg.skitracker.core.coach.ClipDelivery
import com.greg.skitracker.core.coach.ClipExchange
import com.greg.skitracker.core.coach.ClipFile
import com.greg.skitracker.core.coach.ClipHeader
import com.greg.skitracker.core.coach.ClipMatching
import com.greg.skitracker.core.coach.ClipPost
import com.greg.skitracker.core.coach.ClockOffset
import com.greg.skitracker.core.coach.ClockSync
import com.greg.skitracker.core.coach.CoachContext
import com.greg.skitracker.core.coach.CoachEntry
import com.greg.skitracker.core.coach.CoachStore
import com.greg.skitracker.core.coach.HeliumClient
import com.greg.skitracker.core.coach.HeliumException
import com.greg.skitracker.core.coach.RideData
import com.greg.skitracker.core.coach.VideoTime
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.session.FusionService
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.services.Notifications
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.roundToInt

/** Testfeature KI-Technikanalyse: Clips, Zeitabgleich, passende Abfahrt, Auswertung mit Gemini. Ins Netz geht nur, was der Nutzer hier antippt. */
class CoachService(private val c: AppContainer) {
    val store = CoachStore(File(c.context.filesDir, "coach"))
    private val keys = CoachKeyStore(c.context)
    private val prefs = c.context.getSharedPreferences("coach", Context.MODE_PRIVATE)

    private val _clock = MutableStateFlow(readClock())
    /** Letzter Vergleich dieser Handyuhr mit dem Zeitserver. */
    val clock: StateFlow<ClockOffset?> = _clock.asStateFlow()

    private val _hasKey = MutableStateFlow(keys.read() != null)
    val hasKey: StateFlow<Boolean> = _hasKey.asStateFlow()

    sealed interface State {
        data class Running(val text: String) : State
        data class Failed(val message: String) : State
    }

    private val _states = MutableStateFlow<Map<String, State>>(emptyMap())
    val states: StateFlow<Map<String, State>> = _states.asStateFlow()
    private val jobs = ConcurrentHashMap<String, Job>()
    private val clients = ConcurrentHashMap<String, HeliumClient>()

    /** Zuletzt gewählte Angaben, Vorschlag für den nächsten Clip. */
    var lastContext: CoachContext
        get() = CoachContext(prefs.getBoolean("snowboard", true), prefs.getBoolean("regular", true), prefs.getString("level", null) ?: CoachContext.LEVELS[0])
        private set(v) { prefs.edit().putBoolean("snowboard", v.snowboard).putBoolean("regular", v.regular).putString("level", v.level).apply() }

    private val loaded = c.scope.launch(Dispatchers.IO) { store.load() }

    fun setKey(key: String?) { keys.write(key); _hasKey.value = keys.read() != null }

    // Uhr

    private fun readClock(): ClockOffset? = prefs.getString("clock", null)?.split(' ')?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 3 }?.let { ClockOffset(it[0], it[1], it[2]) }

    /** Vergleicht die Uhr, falls das länger als [olderThan] Sekunden her ist. Ohne Netz bleibt der alte Wert. */
    suspend fun syncClock(olderThan: Double = 300.0) {
        val now = System.currentTimeMillis() / 1000.0
        if (_clock.value?.let { abs(now - it.measuredAt) < olderThan } == true) return
        val measured = withContext(Dispatchers.IO) { ClockSync.measure() } ?: return
        prefs.edit().putString("clock", "${measured.offset} ${measured.uncertainty} ${measured.measuredAt}").apply()
        _clock.value = measured
    }

    /** Älter als ein Tag sagt der Vergleich nichts mehr über die Uhr. */
    private fun freshClock(at: Double): ClockOffset? = _clock.value?.takeIf { abs(at - it.measuredAt) < 86_400 }

    // Clips

    /** [startHere] auf der Uhr dieses Handys. */
    fun addRecording(id: String, file: File, startHere: Double, duration: Double, place: GeoPoint?, friendID: String? = null): CoachEntry {
        val o = freshClock(startHere)
        val name = c.crew.state.value.myName.takeIf { it != "Ich" && it.isNotBlank() }
        val entry = store.add(ClipHeader(id, startHere + (o?.offset ?: 0.0), duration, o?.uncertainty, place?.latitude, place?.longitude, name), file, delivery = friendID?.let { delivery(it) })
        if (entry.delivery != null) exchangeClips(force = true)
        return entry
    }

    // Clips an Freunde und von ihnen

    private val exchange = ClipExchange(
        store, ClipPost(), { c.crewLive.state.value.groups.filter { it.others.isNotEmpty() }.map { it.membership } },
        shrink = { from, to -> CoachVideo.shrink(c.context, from, to) },
        onReceived = { entry, from ->
            // Gleich die Uhr vergleichen: Das Netz ist gerade da, und beim Fahren hat das niemand getan.
            syncClock()
            Notifications.clip(c.context, entry.id, friendName(from) ?: entry.header.filmer)
        },
    )
    val exchangeState: StateFlow<ClipExchange.State> = exchange.state
    private var retry: Job? = null

    private fun friendName(id: String) = c.crewLive.state.value.groups.firstNotNullOfOrNull { g -> g.others.firstOrNull { it.id == id } }?.name

    private fun delivery(friendID: String): ClipDelivery? {
        val m = c.crewLive.state.value.membershipOf(friendID) ?: return null
        return ClipDelivery(m.crewID, friendID, friendName(friendID) ?: return null)
    }

    /** Wartende Clips schicken und Angekommenes holen. [force]: jemand schaut gerade zu. */
    fun exchangeClips(force: Boolean = false, inbox: Boolean = true) {
        c.scope.launch(Dispatchers.IO) {
            loaded.join()
            if (!c.crewLive.state.value.hasFriends && !exchange.hasOutgoing) return@launch
            exchange.run(force, inbox)
            val wait = exchange.retryIn ?: return@launch
            synchronized(this@CoachService) {
                retry?.cancel()
                retry = c.scope.launch { delay((wait * 1000).toLong()); exchangeClips() }
            }
        }
    }

    /** Nach jedem Abgleich mit einem Freund, also auch mit dem Handy in der Tasche. */
    fun friendsSynced(waiting: Int) { if (waiting > 0) exchangeClips() }

    /** Nachträglich oder an jemand anderen schicken. */
    fun send(id: String, friendID: String) {
        val d = delivery(friendID) ?: return
        c.scope.launch(Dispatchers.IO) {
            store.update(id) { it.copy(delivery = d) }
            exchangeClips(force = true)
        }
    }

    /** Normales Video aus der Galerie. Ohne verlässliche Startzeit gibt es dazu keine Messwerte. */
    suspend fun addVideo(uri: Uri): CoachEntry {
        val id = UUID.randomUUID().toString()
        val file = File(c.context.cacheDir, "import-$id.mp4")
        try {
            val length = CoachVideo.import(c.context, uri, file, MAX_SECONDS)
            if (length < 1) throw HeliumException("Das Video ist zu kurz.")
            return withContext(Dispatchers.IO) {
                val recorded = runCatching { c.context.contentResolver.openInputStream(uri)?.use { VideoTime.start(it) } }.getOrNull()
                store.add(ClipHeader(id, System.currentTimeMillis() / 1000.0, length), file, plainVideo = true, recordedAt = recorded)
            }
        } finally {
            file.delete()
        }
    }

    suspend fun open(uri: Uri): CoachEntry = withContext(Dispatchers.IO) {
        val input = c.context.contentResolver.openInputStream(uri) ?: throw ClipFile.Broken("Die Datei lässt sich nicht öffnen.")
        input.use { store.receive(it) }
    }

    suspend fun share(entry: CoachEntry) {
        val file = withContext(Dispatchers.IO) {
            val dir = File(c.context.cacheDir, "share").apply { mkdirs() }
            dir.listFiles().orEmpty().filter { it.extension == ClipFile.EXTENSION }.forEach { it.delete() }
            val stamp = LocalDateTime.ofInstant(java.time.Instant.ofEpochMilli((entry.header.start * 1000).toLong()), java.time.ZoneId.systemDefault())
                .format(DateTimeFormatter.ofPattern("yyyy-MM-dd_HH-mm-ss"))
            File(dir, "Clip_$stamp.${ClipFile.EXTENSION}").also { f -> f.outputStream().buffered().use { ClipFile.write(entry.header, store.video(entry.id), it) } }
        }
        val uri = FileProvider.getUriForFile(c.context, "${c.context.packageName}.files", file)
        val send = Intent(Intent.ACTION_SEND).setType("application/octet-stream").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        c.context.startActivity(Intent.createChooser(send, "Clip schicken").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    // Passende Abfahrt

    class Ride(
        val title: String, val piste: String?, private val fused: FusedRun?, private val report: TurnReport?, private val track: List<TrackPoint>,
        private val band: BandSignals?, private val upperBodyLead: Double?, private val clock: Double,
    ) {
        val hasTurns get() = fused != null

        fun data(clipStart: Double, header: ClipHeader): RideData {
            val camera = header.lat?.let { lat -> header.lon?.let { GeoPoint(lat, it) } }
            return if (fused != null && report != null) RideData.from(fused, report, clipStart, header.duration, camera, band, upperBodyLead)
            else RideData.from(track, clipStart + clock,   // Trackpunkte tragen die GPS-Zeit, nicht die Handyuhr
                 header.duration, camera)
        }
    }

    /** Beginn des Videos auf der Uhr dieses Handys. */
    fun startHere(entry: CoachEntry): Double = entry.startHere(freshClock(entry.header.start))

    /** Sucht die Abfahrt zum Clip; null = keine aufgezeichnet. */
    suspend fun ride(entry: CoachEntry): Ride? = withContext(Dispatchers.Default) {
        if (!entry.wantsRide) return@withContext null
        val start = startHere(entry); val end = start + entry.header.duration
        c.tracking.flush()
        val now = System.currentTimeMillis() / 1000.0
        for (day in c.store.allDays().filter { it.startDate <= end && (it.endDate ?: now) >= start }) {
            val segments = c.store.segments(day)
            val runs = segments.filter { it.kind == SegmentKind.RUN }
            val run = ClipMatching.best(runs.map { it.start to it.end }, start, entry.header.duration)?.let { runs[it] } ?: continue
            return@withContext load(day, run, runs.indexOf(run) + 1, start, end)
        }
        null
    }

    private suspend fun load(day: DayRecord, run: Segment, number: Int, start: Double, end: Double): Ride {
        if (!day.isActive && !c.store.hasFusedRun(run.start, run.end, day) && c.fusion.hasRawData(day)) c.fusion.fuse(run, day)
        val fused = c.store.fusedRun(run.start, run.end, day)
        val report = fused?.let { TurnSegmentation.analyze(it, day.mode.trackingTuning.turns, c.terrain(day.resortID)) }
        val points = c.store.points(day)
        val track = points.subList(run.startIndex.coerceAtMost(points.size), (run.endIndex + 1).coerceAtMost(points.size))
        val (band, lead) = if (fused != null && !day.isActive) band(day, run, start, end) else null to null
        val resort = c.resort(day.resortID) ?: c.defaultResort
        val middle = (start + end) / 2
        val match = run.matches?.firstOrNull { m ->
            m.key != null && points.getOrNull(m.startIndex)?.let { it.timestamp <= middle } == true && points.getOrNull(m.endIndex)?.let { it.timestamp >= middle } == true
        }
        val name = match?.key?.let { resort?.titleForGroup(it) }
        val slope = report?.let { r -> fused.let { f -> r.turns.filter { f.startDate + it.end > start && f.startDate + it.start < end }.mapNotNull { it.terrainSlope } } }?.takeIf { it.isNotEmpty() }?.average()
        val piste = listOfNotNull(name, match?.key?.let { resort?.pisteForGroup(it)?.difficulty?.title }, slope?.let { "Hang etwa ${it.roundToInt()}°" }).joinToString(", ").ifEmpty { null }
        return Ride("Abfahrt $number" + (name?.let { " · $it" } ?: ""), piste, fused, report, track, band, lead, freshClock(start)?.offset ?: 0.0)
    }

    /** Banddaten nur, wenn der Zeitabgleich und die Achsen stimmen. */
    private fun band(day: DayRecord, run: Segment, start: Double, end: Double): Pair<BandSignals?, Double?> {
        for (raw in c.fusion.rawFiles(day)) {
            val file = File(raw.parentFile, "${raw.nameWithoutExtension}.${BandFile.FILE_EXTENSION}")
            if (!file.exists()) continue
            val analyzer = BandAnalyzer()
            val result = try { analyzer.analyze(file, FusionService.imuFile(raw)) } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null } ?: continue
            val s = result.signals
            if (s.start > start || s.start + s.duration < end) continue
            if (result.report.sync?.reliable != true || result.report.axesDisagree) return null to null
            return s to analyzer.section(s, run.start, run.end).upperBodyLead
        }
        return null to null
    }

    // Auswertung

    fun analyze(id: String, context: CoachContext, ride: Ride?) {
        val key = keys.read() ?: return
        val entry = store.entry(id) ?: return
        if (jobs[id]?.isActive == true) return
        lastContext = context
        jobs[id] = c.scope.launch {
            fun say(text: String) = _states.update { it + (id to State.Running(text)) }
            val prepared = File(c.context.cacheDir, "coach-$id.mp4")
            try {
                say(if (ride == null) "Video wird vorbereitet …" else "Messwerte werden ins Video gerechnet …")
                val duration = entry.header.duration
                val full = context.copy(piste = ride?.piste)
                val data = ride?.data(startHere(entry), entry.header) ?: RideData()
                CoachVideo.prepare(c.context, store.video(id), data, prepared)
                val chart = CoachVideo.chart(data, duration)?.let { CoachVideo.png(it) }
                val report = HeliumClient(key).also { clients[id] = it }.analyze(prepared, chart, data, full, duration) { step ->
                    say(
                        when (step) {
                            HeliumClient.Step.UPLOAD -> "Video wird zu Google geladen …"
                            HeliumClient.Step.PROCESSING -> "Google bereitet das Video vor …"
                            HeliumClient.Step.THINKING -> "Gemini schaut sich deine Fahrt an. Das dauert ein, zwei Minuten …"
                        },
                    )
                }
                store.update(id) { it.copy(context = full, data = data, report = report, analyzedAt = System.currentTimeMillis() / 1000.0, feedback = emptyMap()) }
                _states.update { it - id }
            } catch (e: CancellationException) {
                _states.update { it - id }
                throw e
            } catch (e: HeliumException) {
                _states.update { it + (id to State.Failed(e.message ?: "Die Auswertung ist fehlgeschlagen.")) }
            } catch (e: Exception) {
                _states.update { it + (id to State.Failed("Die Auswertung ist fehlgeschlagen. Versuch es noch einmal.")) }
            } finally {
                clients.remove(id)
                prepared.delete()
            }
        }
    }

    fun cancel(id: String) {
        jobs[id]?.cancel()
        c.scope.launch(Dispatchers.IO) { clients[id]?.abort() }
    }

    fun delete(id: String) { cancel(id); _states.update { it - id }; store.delete(id) }

    companion object {
        /** Längster Clip, s. */
        const val MAX_SECONDS = 60.0
    }
}
