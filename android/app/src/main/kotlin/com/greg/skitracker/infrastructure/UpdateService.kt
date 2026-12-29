package com.greg.skitracker.infrastructure

import android.content.Context
import com.greg.skitracker.app.AppVersion
import com.greg.skitracker.core.status.httpGet
import com.greg.skitracker.core.update.AppRelease
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

/**
 * Sucht auf GitHub nach einer neueren Android-Version (wie `UpdateService.swift`). Beim Öffnen der App höchstens
 * stündlich, beim Öffnen der Einstellungen höchstens einmal pro Minute, nie während einer Aufzeichnung. Eine schon
 * gefundene Version bleibt beim Nachsehen stehen. Schickt nichts über den Nutzer mit.
 */
class UpdateService(context: Context) {
    data class State(val newer: AppRelease? = null, val checking: Boolean = false, val checked: Double? = null, val failed: Boolean = false)

    private val prefs = context.getSharedPreferences("update", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(State(checked = prefs.getLong("checked", 0L).takeIf { it > 0 }?.toDouble()))
    val state: StateFlow<State> = _state.asStateFlow()

    suspend fun check(force: Boolean = false, recording: Boolean = false, interval: Double = AUTOMATIC_INTERVAL) {
        val now = System.currentTimeMillis() / 1000.0
        val s = _state.value
        if (s.checking) return
        if (!force && (recording || kotlin.math.abs(now - (s.checked ?: 0.0)) < interval)) return
        _state.value = s.copy(checking = true)
        val text = withContext(Dispatchers.IO) { httpGet(AppRelease.FEED) }
        val latest = text?.let { runCatching { AppRelease.latest(it) }.getOrNull() }
        prefs.edit().putLong("checked", now.toLong()).apply()
        val newer = if (text == null) s.newer else latest?.takeIf { it.code > AppRelease.code(AppVersion.BUILD, AppVersion.PATCH) }
        _state.value = State(newer = newer, checking = false, checked = now, failed = text == null)
    }

    companion object {
        /** Beim Öffnen der App höchstens einmal pro Stunde nachsehen, s. */
        const val AUTOMATIC_INTERVAL = 3600.0
        /** Beim Öffnen der Einstellungen fast immer: Der Knopf soll die neueste Version laden, nicht die von gestern. */
        const val SETTINGS_INTERVAL = 60.0
    }
}
