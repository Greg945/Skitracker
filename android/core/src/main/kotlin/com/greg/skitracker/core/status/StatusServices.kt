package com.greg.skitracker.core.status

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.routing.SkiNetwork
import com.greg.skitracker.core.routing.WayHome
import com.greg.skitracker.core.sun.SunService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import kotlin.math.abs

private fun nowSeconds(): Time = System.currentTimeMillis() / 1000.0

/** Einfache GET-Abfrage ohne Kennung des Nutzers; null bei Fehler oder anderem Status als 200. */
fun httpGet(url: String): String? = runCatching {
    val conn = URL(url).openConnection() as HttpURLConnection
    conn.connectTimeout = 20_000
    conn.readTimeout = 20_000
    conn.useCaches = false
    try {
        if (conn.responseCode != 200) null else conn.inputStream.bufferedReader().readText()
    } finally {
        conn.disconnect()
    }
}.getOrNull()

/**
 * Offene Lifte und Pisten sowie die Lawinenstufe (wie `ResortStatusService.swift`). Lädt nur, wenn eine Ansicht
 * danach fragt oder eine Navigation geplant wird, höchstens alle 15 Minuten, und schickt nichts außer der Abfrage
 * selbst. Ohne Netz bleibt der letzte Stand mit seiner Uhrzeit stehen.
 */
class ResortStatusService(
    /** Übliche Betriebszeiten aus dem Paket. */
    val hours: LiftHours?,
    private val cache: File?,
    private val fetch: suspend (String) -> String? = { withContext(Dispatchers.IO) { httpGet(it) } },
    private val now: () -> Time = ::nowSeconds,
) {
    @Serializable
    private data class Stored(val status: ResortStatus? = null, val avalanche: AvalancheBulletin? = null)

    private val json = Json { ignoreUnknownKeys = true }
    private val _status = MutableStateFlow<ResortStatus?>(null)
    val status: StateFlow<ResortStatus?> = _status.asStateFlow()
    private val _avalanche = MutableStateFlow<AvalancheBulletin?>(null)
    val avalanche: StateFlow<AvalancheBulletin?> = _avalanche.asStateFlow()
    private val _loading = MutableStateFlow(false)
    val loading: StateFlow<Boolean> = _loading.asStateFlow()
    /** Letzter Versuch ohne Erfolg (kein Netz oder die Seite sieht anders aus). */
    @Volatile var failed = false
        private set
    private var lastAttempt = Double.NEGATIVE_INFINITY
    private val mutex = Mutex()

    init {
        runCatching {
            val s = json.decodeFromString(Stored.serializer(), cache!!.readText())
            _status.value = s.status
            _avalanche.value = s.avalanche
        }
    }

    /** Stand, der für die Navigation zählt; null, wenn er zu alt ist. */
    val fresh: ResortStatus? get() = _status.value?.takeIf { it.isFresh(now()) }
    /** Gültige Lawinenstufe. */
    val currentAvalanche: AvalancheBulletin? get() = _avalanche.value?.takeIf { it.isValid(now()) }
    /** Geschlossenes, das die Navigation meidet (nur mit frischem Stand). */
    val closedGroups: Set<String> get() = fresh?.closedGroups ?: emptySet()

    suspend fun refresh(force: Boolean = false) {
        if (mutex.isLocked) { mutex.withLock { }; return }
        mutex.withLock {
            val t = now()
            val age = t - (_status.value?.fetched ?: Double.NEGATIVE_INFINITY)
            val wait = if (failed) RETRY_INTERVAL else REFRESH_INTERVAL
            if (!force && !(age >= REFRESH_INTERVAL && t - lastAttempt >= wait)) return
            lastAttempt = t
            _loading.value = true
            try { load() } finally { _loading.value = false }
        }
    }

    private suspend fun load() = coroutineScope {
        val page = async { fetch(ResortStatus.PAGE) }
        val bulletin = async { fetch(AvalancheBulletin.FEED) }
        val html = page.await()
        val caaml = bulletin.await()
        if (html != null) {
            val parsed = withContext(Dispatchers.Default) { ResortStatusParser.parse(html, now(), SunService.ZONE) }
            if (parsed != null) _status.value = parsed
            failed = parsed == null
        } else {
            failed = true
        }
        caaml?.let { runCatching { AvalancheBulletin.parse(it, fetched = now()) }.getOrNull() }?.let { _avalanche.value = it }
        cache?.let { f ->
            runCatching {
                val tmp = File(f.parentFile, f.name + ".tmp")
                tmp.writeText(json.encodeToString(Stored.serializer(), Stored(_status.value, _avalanche.value)))
                tmp.renameTo(f)
            }
        }
    }

    companion object {
        const val REFRESH_INTERVAL = 15 * 60.0
        /** Nach einem Fehler nicht dauernd neu versuchen. */
        const val RETRY_INTERVAL = 60.0
    }
}

/**
 * „Spätestens 15:20 los“ (wie `WayHomeService.swift`): rechnet aus Netz, Betriebszeiten und Können, bis wann der
 * Heimweg noch klappt. Rechnet ohne Netz mit den üblichen Zeiten; ein frischer Stand von heute geht vor.
 */
class WayHomeService(
    initialBase: WayHome.Base = WayHome.Base.ISCHGL,
    initialRemind: Boolean = true,
    private val save: (WayHome.Base, Boolean) -> Unit = { _, _ -> },
    /** Mitteilung „Zeit für den Heimweg“ (Titel, Text). */
    private val notify: (String, String) -> Unit = { _, _ -> },
) {
    data class Info(
        /** Späteste Abfahrt. */
        val latest: Time,
        val base: WayHome.Base,
        /** Der Lift, der knapp wird; null = man kommt ohne Lift ins Tal. */
        val lift: String?,
        /** Zeiten vom heutigen Stand (sonst aus dem Paket). */
        val isLive: Boolean,
    ) {
        fun remaining(now: Time): Double = latest - now
    }

    data class State(
        val info: Info? = null,
        /** Es gibt heute keinen Weg mehr mit Lift und Ski (nur wenn der Standort im Gebiet liegt). */
        val isStranded: Boolean = false,
        /** Mit dem gewählten Können geht es nicht mehr, über schwarze Pisten oder Skirouten schon. */
        val needsHarderPistes: Boolean = false,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    var base: WayHome.Base = initialBase
        set(value) { field = value; save(value, remind); reset() }
    /** Mitteilung, wenn es während der Aufzeichnung knapp wird. */
    var remind: Boolean = initialRemind
        set(value) { field = value; save(base, value) }

    private data class Key(val base: WayHome.Base, val ability: SkiNetwork.Ability, val statusTime: Time?)

    private var model: WayHome? = null
    private var modelKey: Key? = null
    private var lastUpdate = Double.NEGATIVE_INFINITY
    @Volatile private var updating = false
    private var remindedOn: java.time.LocalDate? = null

    private fun reset() {
        model = null; modelKey = null; _state.value = State()
        lastUpdate = Double.NEGATIVE_INFINITY
    }

    private fun clear() { if (_state.value != State()) _state.value = State() }

    private fun day(t: Time) = Instant.ofEpochSecond(t.toLong()).atZone(SunService.ZONE).toLocalDate()

    /** Neu rechnen, höchstens einmal pro Minute. [location] null = kein Standort im Gebiet. */
    suspend fun update(
        location: GeoPoint?, resort: Resort, network: SkiNetwork?, ability: SkiNetwork.Ability,
        status: ResortStatus?, hours: LiftHours?, now: Time = nowSeconds(), recording: Boolean,
    ) {
        if (network == null || hours == null || updating || abs(now - lastUpdate) < UPDATE_INTERVAL) return
        if (location == null || !resort.manifest.contains(location) ||
            WayHome.valleyStations(base, resort).any { GeoMath.distance(it, location) < HOME_RADIUS }
        ) { clear(); return }
        updating = true
        try {
            lastUpdate = now
            val live = status?.takeIf { day(it.asOf) == day(now) }
            val key = Key(base, ability, live?.fetched)
            val base = base
            val closing = hours.updated(live)
            val closed = live?.closedGroups ?: emptySet()
            if (modelKey != key || model == null) {
                model = withContext(Dispatchers.Default) { WayHome(network, resort, base, closing, closed, ability) }
                modelKey = key
            }
            val m = model ?: return
            if (!m.isOnNetwork(location)) { clear(); return }
            val midnight = day(now).atStartOfDay(SunService.ZONE).toEpochSecond().toDouble()
            val answer = m.latestDeparture(location)
            if (answer == null) {
                val harder = ability != SkiNetwork.Ability.EXPERT && withContext(Dispatchers.Default) {
                    WayHome(network, resort, base, closing, closed, SkiNetwork.Ability.EXPERT).latestDeparture(location) != null
                }
                _state.value = State(null, isStranded = true, needsHarderPistes = harder)
                return
            }
            val info = Info(midnight + answer.latest, base, answer.criticalLift?.let { resort.titleForGroup(it) }, live != null)
            _state.value = State(info)
            if (recording) remindIfNeeded(info, now)
        } finally {
            updating = false
        }
    }

    /** Grenzen für eine Runde, die jetzt beginnt (iOS 4.26). null ohne Standort im Gebiet: Dann wird für einen anderen Tag geplant. */
    fun tourLimits(hours: LiftHours?, status: ResortStatus?, now: Time = nowSeconds()): com.greg.skitracker.core.routing.PisteTour.Limits? {
        val s = _state.value
        if (s.info == null && !s.isStranded) return null
        val m = model ?: return null
        val h = hours ?: return null
        val live = status?.takeIf { day(it.asOf) == day(now) }
        val midnight = day(now).atStartOfDay(SunService.ZONE).toEpochSecond().toDouble()
        return com.greg.skitracker.core.routing.PisteTour.Limits(now - midnight, h.updated(live), m)
    }

    private fun remindIfNeeded(info: Info, now: Time) {
        if (!remind) return
        val text = reminder(info, now) ?: return
        if (remindedOn == day(now)) return
        remindedOn = day(now)
        notify("Zeit für den Heimweg", text)
    }

    companion object {
        /** So lange nach der spätesten Zeit lohnt es sich noch, sofort loszufahren (Reserve von zwei Liften), s. */
        const val LATE_LIMIT = 20 * 60.0

        /** Text der Mitteilung, null = (noch) keine. Auch kurz nach der spätesten Zeit (iOS 4.45): Sie enthält eine Reserve, und wer
         *  eben erst auf die andere Bergseite gefahren ist, hatte noch keine Warnung. */
        fun reminder(info: Info, now: Time): String? {
            val lift = info.lift ?: return null
            val left = info.remaining(now)
            if (left > REMINDER_LEAD || left <= -LATE_LIMIT) return null
            if (left <= 0) return "Fahr jetzt gleich los: $lift ist für den Weg nach ${info.base.title} schon knapp."
            val time = Instant.ofEpochSecond(info.latest.toLong()).atZone(SunService.ZONE)
            return "Fahr spätestens um %02d:%02d Uhr los, sonst wird %s knapp für den Weg nach %s.".format(time.hour, time.minute, lift, info.base.title)
        }

        /** So nah an einer Talstation ist man schon zu Hause, m. */
        const val HOME_RADIUS = 500.0
        /** So viel vorher kommt die Mitteilung, s. */
        const val REMINDER_LEAD = 30 * 60.0
        const val UPDATE_INTERVAL = 60.0
    }
}
