package com.greg.skitracker.infrastructure

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Legt die Strava-Dateien in „Downloads/Skitracker/Strava“ ab, damit der Browser sie beim Hochladen findet. */
object StravaFiles {
    data class Saved(val uri: Uri, val name: String)

    // Nicht „fit“-spezifisch: Bei unbekannten Typen lässt Android die Endung des Namens in Ruhe.
    const val MIME = "application/octet-stream"

    private val folder = Environment.DIRECTORY_DOWNLOADS + "/Skitracker/Strava/"
    private val collection get() = MediaStore.Downloads.EXTERNAL_CONTENT_URI
    // Wer schnell zwischen Ski und Snowboard wechselt, startet zwei Läufe für dieselbe Datei.
    private val lock = Mutex()

    /** Überschreibt die eigene Datei desselben Tages, statt „(1)“ anzulegen. */
    suspend fun save(context: Context, name: String, data: ByteArray): Saved = lock.withLock {
        val resolver = context.contentResolver
        existing(context, name)?.let { uri ->
            // Kann scheitern, wenn die Datei von Hand gelöscht wurde; dann entsteht sie unten neu.
            val written = runCatching { resolver.openOutputStream(uri, "wt")!!.use { it.write(data) } }.isSuccess
            if (written) return@withLock Saved(uri, name)
            runCatching { resolver.delete(uri, null, null) }
        }
        val uri = resolver.insert(
            collection,
            ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, MIME)
                put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            },
        ) ?: error("Strava-Datei ließ sich nicht anlegen.")
        try {
            resolver.openOutputStream(uri)!!.use { it.write(data) }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // Liegt dort schon eine fremde Datei (z. B. nach einer Neuinstallation), vergibt Android einen anderen Namen.
        Saved(uri, displayName(context, uri) ?: name)
    }

    private fun existing(context: Context, name: String): Uri? = context.contentResolver.query(
        collection, arrayOf(MediaStore.MediaColumns._ID),
        "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?", arrayOf(folder, name), null,
    )?.use { if (it.moveToFirst()) ContentUris.withAppendedId(collection, it.getLong(0)) else null }

    private fun displayName(context: Context, uri: Uri): String? =
        context.contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
}
