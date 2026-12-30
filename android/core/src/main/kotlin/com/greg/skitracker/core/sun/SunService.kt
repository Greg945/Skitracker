package com.greg.skitracker.core.sun

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.weather.ResortWeather
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.coroutines.coroutineContext
import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Sonne auf den Pisten (wie `SunService.swift`): baut den Berghorizont einmal im Hintergrund auf und hält den
 * aktuellen Stand für Karte und Pistenplan. Rechnet nur, solange eine Ansicht [run] laufen lässt (sichtbar, App im
 * Vordergrund), und komplett offline.
 */
class SunService(
    private val resort: Resort?,
    private val scope: CoroutineScope,
    isOn: Boolean = true,
    /** Wird gerufen, wenn der Nutzer die Ebene ein- oder ausschaltet (zum Speichern). */
    private val onToggle: (Boolean) -> Unit = {},
    /** Feste Uhr für Tests, null = echte Zeit. */
    private val fixedNow: Time? = null,
    private val terrain: () -> ElevationModel?,
) {
    private val _snapshot = MutableStateFlow<SunSnapshot?>(null)
    /** Aktueller Stand, null solange noch nichts berechnet ist. */
    val snapshot: StateFlow<SunSnapshot?> = _snapshot.asStateFlow()

    private val _preview = MutableStateFlow<Time?>(null)
    /** Am Zeitregler gewählte Uhrzeit; null = jetzt (Regler zu). Wird nicht gespeichert. */
    val preview: StateFlow<Time?> = _preview.asStateFlow()

    private val _isOn = MutableStateFlow(isOn)
    /** Sonne auf Karte und Pistenplan zeigen. */
    val isOn: StateFlow<Boolean> = _isOn.asStateFlow()

    private var building: Deferred<SunExposure?>? = null
    private val updating = Mutex()
    private val buildLock = Mutex()

    val now: Time get() = fixedNow ?: (System.currentTimeMillis() / 1000.0)

    private val center: GeoPoint? = resort?.manifest?.center?.takeIf { it.size == 2 }?.let { GeoPoint(it[1], it[0]) }

    fun setOn(on: Boolean) {
        _isOn.value = on
        onToggle(on)
        if (!on) _preview.value = null
    }

    /** Hält [snapshot] aktuell, bis die umgebende Coroutine endet. */
    suspend fun run() {
        while (coroutineContext.isActive) {
            // Eine Auswahl von gestern sagt nichts mehr über heute.
            _preview.value?.let { p -> if (SolarPosition.dayOf(p, ZONE) != SolarPosition.dayOf(now, ZONE)) _preview.value = null }
            update()
            delay((REFRESH_INTERVAL * 1000).toLong())
        }
    }

    /**
     * Rechnet für die gewählte Uhrzeit bzw. jetzt. Beim Ziehen am Regler kommen neue Zeiten schneller als
     * Ergebnisse: Es läuft höchstens eine Rechnung, danach zählt nur die zuletzt gewählte Zeit.
     */
    private suspend fun update() {
        if (!updating.tryLock()) return
        try {
            val exposure = exposure() ?: return
            var chosen: Time?
            do {
                chosen = _preview.value
                val date = chosen ?: now
                val new = withContext(Dispatchers.Default) { exposure.snapshot(date) }
                if (new != _snapshot.value) _snapshot.value = new
            } while (chosen != _preview.value)
        } finally {
            updating.unlock()
        }
    }

    // Zeitregler

    /** Bereich des Reglers: heute von Sonnenaufgang bis -untergang. */
    val daylight: TimeSpan? get() = center?.let { SolarPosition.daylight(now, it, ZONE) }

    /** Regler öffnen: bei der aktuellen Uhrzeit, nachts bei der Mitte des Tages. */
    fun openPreview() {
        val day = daylight ?: return
        select(if (now in day) now else day.start + day.duration / 2)
    }

    /** Regler schließen, wieder jetzt zeigen. */
    fun closePreview() {
        _preview.value = null
        scope.launch { update() }
    }

    /** Uhrzeit wählen, gerundet auf 5 min. */
    fun select(date: Time) {
        val rounded = (date / 300).roundToLong() * 300.0
        if (rounded == _preview.value) return
        _preview.value = rounded
        scope.launch { update() }
    }

    /** Sonnenzeiten einer Piste heute. */
    suspend fun today(group: String): SunDay? {
        val exposure = exposure() ?: return null
        val date = now
        return withContext(Dispatchers.Default) { exposure.day(group, date, ZONE) }
    }

    /** Einmal je App-Start, etwa eine Sekunde Rechenzeit. */
    private suspend fun exposure(): SunExposure? {
        val task = buildLock.withLock {
            building ?: run {
                val r = resort ?: return null
                val t = terrain() ?: return null
                scope.async(Dispatchers.Default) { runCatching { SunExposure(r, t) }.getOrNull() }.also { building = it }
            }
        }
        return task.await()
    }

    companion object {
        /** So oft wird der Stand erneuert (die Sonne wandert in 5 Minuten gut 1° weiter), s. */
        const val REFRESH_INTERVAL = 300.0
        /** Ältere Wetterdaten sagen nichts mehr über die Wolken von jetzt, s. */
        const val MAX_WEATHER_AGE = 2 * 3600.0
        /** So lange gilt die stündliche Vorhersage ohne neuen Abruf (Funkloch am Berg), s. */
        const val MAX_FORECAST_AGE = 12 * 3600.0
        /** Uhrzeit und Kalendertag gelten am Skigebiet, nicht in der Zeitzone des Handys. */
        val ZONE: ZoneId = ZoneId.of("Europe/Vienna")

        /**
         * Was am Berg zu dieser Zeit die Sonne verdeckt: für jetzt das gemessene Wetter, sonst die Stunde der Vorhersage,
         * die am nächsten liegt. null bei Sonne und ohne brauchbare Wetterdaten.
         */
        fun cover(weather: ResortWeather?, date: Time, now: Time): SunCover? {
            val w = weather ?: return null
            val age = abs(now - w.fetched)
            val halfHour = 1800.0
            if (age < MAX_WEATHER_AGE && abs(date - now) < halfHour) return SunCover.of(w.summit.current.code)
            if (age >= MAX_FORECAST_AGE) return null
            val hour = w.summit.hours.minByOrNull { abs(it.time - date) }?.takeIf { abs(it.time - date) <= halfHour } ?: return null
            return SunCover.of(hour.code)
        }
    }
}

/** Was die Sonne auf den Pisten verdeckt. */
enum class SunCover {
    CLOUDS, FOG;

    companion object {
        /** WMO-Wettercode: ab „Bedeckt“ (3) scheint keine Sonne, 45 und 48 sind Nebel. */
        fun of(code: Int): SunCover? = when {
            code < 3 -> null
            code == 45 || code == 48 -> FOG
            else -> CLOUDS
        }
    }
}

/** Texte zur Sonne auf einer Piste, Uhrzeiten am Skigebiet (wie `SunText` auf iOS). */
object SunText {
    private val format = DateTimeFormatter.ofPattern("HH:mm", Locale.forLanguageTag("de-AT")).withZone(SunService.ZONE)

    fun time(date: Time): String = format.format(Instant.ofEpochMilli((date * 1000).roundToLong()))

    /** „Sonnig 09:40–14:20 Uhr“, bei Unterbrechungen mehrere Zeiten. */
    fun windows(day: SunDay): String {
        if (day.windows.isEmpty()) return if (day.maxShare > 0) "Heute nur teilweise sonnig" else "Heute den ganzen Tag im Schatten"
        return "Sonnig " + day.windows.joinToString(" und ") { "${time(it.start)}–${time(it.end)}" } + " Uhr"
    }

    /**
     * Was gerade gilt: „Jetzt sonnig, noch bis 14:20 Uhr“. [preview]: am Zeitregler gewählte Uhrzeit,
     * dann „Um 13:00 Uhr sonnig, noch bis 14:20 Uhr“.
     */
    fun status(day: SunDay, now: Time, preview: Time? = null): String {
        val date = preview ?: now
        val whenText = preview?.let { "Um ${time(it)} Uhr" } ?: "Jetzt"
        day.windows.firstOrNull { it.start <= date && date < it.end }?.let { return "$whenText sonnig, noch bis ${time(it.end)} Uhr" }
        day.next(date)?.let { return "$whenText schattig, Sonne ab ${time(it.start)} Uhr" }
        if (day.windows.isEmpty()) return windows(day)
        return if (preview == null) "Heute keine Sonne mehr" else "$whenText keine Sonne mehr"
    }

    /** „Gerade verdecken Wolken die Sonne“, am Zeitregler „Um 13:00 Uhr verdecken Wolken die Sonne“. */
    fun covered(cover: SunCover, preview: Time? = null): String {
        val whenText = preview?.let { "Um ${time(it)} Uhr" } ?: "Gerade"
        return when (cover) {
            SunCover.CLOUDS -> "$whenText verdecken Wolken die Sonne"
            SunCover.FOG -> "$whenText verdeckt Nebel die Sonne"
        }
    }
}
