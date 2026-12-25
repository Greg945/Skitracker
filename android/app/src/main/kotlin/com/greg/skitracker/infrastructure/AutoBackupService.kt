package com.greg.skitracker.infrastructure

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import com.greg.skitracker.app.AppVersion
import com.greg.skitracker.core.backup.AutoBackup
import com.greg.skitracker.core.crew.RatingBook
import com.greg.skitracker.core.store.DayStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

/**
 * Sichert nach jedem Skitag von selbst in „Downloads/Skitracker“ und behält die letzten [AutoBackup.KEEP] Stände
 * (wie `AutoBackupService.swift`). Anders als auf dem iPhone überstehen die Dateien dort auch ein Löschen der App.
 */
class AutoBackupService(private val context: Context, private val store: DayStore, private val ratings: () -> RatingBook) {
    data class State(val enabled: Boolean, val lastBackup: Double?, val lastExport: Double?, val error: String? = null)

    private val prefs = context.getSharedPreferences("autobackup", Context.MODE_PRIVATE)
    private fun Double.orNullIfZero() = takeIf { it > 0 }
    private val _state = MutableStateFlow(
        State(
            prefs.getBoolean("enabled", true),
            prefs.getLong("last", 0L).toDouble().orNullIfZero(),
            prefs.getLong("export", 0L).toDouble().orNullIfZero(),
        ),
    )
    val state: StateFlow<State> = _state.asStateFlow()

    fun setEnabled(on: Boolean) {
        prefs.edit().putBoolean("enabled", on).apply()
        _state.value = _state.value.copy(enabled = on)
    }

    fun noteExport() {
        val now = System.currentTimeMillis() / 1000.0
        prefs.edit().putLong("export", now.toLong()).apply()
        _state.value = _state.value.copy(lastExport = now)
    }

    fun needsExport(dayCount: Int): Boolean = AutoBackup.needsExport(dayCount, _state.value.lastExport, System.currentTimeMillis() / 1000.0)

    /** Nach dem Beenden eines Skitags. Schreibt erst vollständig, räumt danach alte Stände weg. */
    suspend fun run() {
        if (!_state.value.enabled || store.allDays().none { !it.isActive }) return
        val now = System.currentTimeMillis() / 1000.0
        val error = withContext(Dispatchers.IO) {
            runCatching {
                val text = store.exportBackup(AppVersion.display, now, ratings()).encode()
                write(AutoBackup.fileName(now), text)
                cleanUp()
            }.exceptionOrNull()?.message
        }
        if (error == null) {
            prefs.edit().putLong("last", now.toLong()).apply()
            _state.value = _state.value.copy(lastBackup = now, error = null)
        } else {
            _state.value = _state.value.copy(error = error)
        }
    }

    private val collection get() = MediaStore.Downloads.EXTERNAL_CONTENT_URI
    private val folder = Environment.DIRECTORY_DOWNLOADS + "/Skitracker/"

    private fun write(name: String, text: String) {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: error("Backup-Datei ließ sich nicht anlegen.")
        try {
            resolver.openOutputStream(uri)!!.use { it.write(text.toByteArray()) }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    /** Nur eigene Dateien; der Name sortiert nach Datum. */
    private fun cleanUp() {
        val resolver = context.contentResolver
        val found = HashMap<String, Long>()
        val sizes = HashMap<String, Long>()
        resolver.query(
            collection, arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME, MediaStore.MediaColumns.SIZE),
            "${MediaStore.MediaColumns.RELATIVE_PATH} = ?", arrayOf(folder), null,
        )?.use { c ->
            while (c.moveToNext()) { found[c.getString(1)] = c.getLong(0); sizes[c.getString(1)] = c.getLong(2) }
        }
        for (old in AutoBackup.outdated(sizes)) {
            found[old]?.let { resolver.delete(ContentUris.withAppendedId(collection, it), null, null) }
        }
    }
}
