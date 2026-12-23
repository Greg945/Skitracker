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
 * Sucht auf GitHub nach einer neueren Android-Version (wie `UpdateService.swift`). Von selbst höchstens einmal am Tag,
 * nur mit offener App und nie während einer Aufzeichnung. Schickt nichts über den Nutzer mit.
 */
class UpdateService(context: Context) {
    data class State(val newer: AppRelease? = null, val checking: Boolean = false, val checked: Double? = null, val failed: Boolean = false)

    private val prefs = context.getSharedPreferences("update", Context.MODE_PRIVATE)
    private val _state = MutableStateFlow(State(checked = prefs.getLong("checked", 0L).takeIf { it > 0 }?.toDouble()))
    val state: StateFlow<State> = _state.asStateFlow()

    suspend fun check(force: Boolean = false, recording: Boolean = false) {
        val now = System.currentTimeMillis() / 1000.0
        val s = _state.value
        if (s.checking) return
        if (!force && (recording || now - (s.checked ?: 0.0) < 24 * 3600)) return
        _state.value = s.copy(checking = true)
        val text = withContext(Dispatchers.IO) { httpGet(AppRelease.FEED) }
        val latest = text?.let { runCatching { AppRelease.latest(it) }.getOrNull() }
        prefs.edit().putLong("checked", now.toLong()).apply()
        _state.value = State(newer = latest?.takeIf { it.build > AppVersion.BUILD }, checking = false, checked = now, failed = text == null)
    }
}
