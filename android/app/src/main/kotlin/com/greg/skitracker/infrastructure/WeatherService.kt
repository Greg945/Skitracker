package com.greg.skitracker.infrastructure

import com.greg.skitracker.core.weather.OpenMeteo
import com.greg.skitracker.core.weather.ResortWeather
import com.greg.skitracker.core.weather.WeatherPoints
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Wetter am Skigebiet (Tal und Berg) von Open-Meteo, höchstens stündlich, letzte Antwort auf der Platte.
 * Schickt nur die Koordinaten des Skigebiets, nie den eigenen Standort (wie `WeatherService.swift`).
 */
class WeatherService(private val points: WeatherPoints?, private val cacheFile: File) {
    private val _weather = MutableStateFlow<ResortWeather?>(null)
    val weather: StateFlow<ResortWeather?> = _weather.asStateFlow()
    private val _error = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = _error.asStateFlow()
    @Volatile private var loading = false

    val isAvailable: Boolean get() = points != null

    init {
        // Cache: erste Zeile = Abrufzeit (s), danach die Antwort von Open-Meteo.
        runCatching {
            val lines = cacheFile.readText()
            val fetched = lines.substringBefore('\n').toDouble()
            _weather.value = OpenMeteo.parse(lines.substringAfter('\n'), fetched)
        }
    }

    suspend fun refresh(force: Boolean = false) {
        val p = points ?: return
        if (loading) return
        val now = System.currentTimeMillis() / 1000.0
        val w = _weather.value
        if (!force && w != null && now - w.fetched < MAX_AGE) return
        loading = true
        try {
            val text = withContext(Dispatchers.IO) {
                val conn = URL(OpenMeteo.url(p)).openConnection() as HttpURLConnection
                conn.connectTimeout = 15_000
                conn.readTimeout = 15_000
                try {
                    if (conn.responseCode != 200) error("HTTP ${conn.responseCode}")
                    conn.inputStream.bufferedReader().use { it.readText() }
                } finally {
                    conn.disconnect()
                }
            }
            _weather.value = OpenMeteo.parse(text, now)
            _error.value = null
            withContext(Dispatchers.IO) { runCatching { cacheFile.writeText("$now\n$text") } }
        } catch (e: Exception) {
            _error.value = if (_weather.value == null) "Wetter nicht verfügbar (kein Netz?)" else null
        } finally {
            loading = false
        }
    }

    companion object {
        const val MAX_AGE = 3600.0
    }
}
