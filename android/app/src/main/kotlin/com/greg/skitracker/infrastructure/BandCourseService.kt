package com.greg.skitracker.infrastructure

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.greg.skitracker.app.AppContainer
import com.greg.skitracker.core.band.BandCourse
import com.greg.skitracker.core.band.CourseRemote
import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.core.learn.SnowboardCourse
import com.greg.skitracker.services.BandCourseForegroundService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import java.io.File

/**
 * Snowboard-Kurs auf dem Huawei Band: reicht die Zifferblatt-Dateien an „Gadgetbridge IMU“ weiter und nimmt dessen Meldungen entgegen.
 * Was wann installiert und gelöscht wird, entscheidet [BandCourse] in `:core`. Läuft im [BandCourseForegroundService].
 */
class BandCourseService(private val context: Context, private val c: AppContainer) {
    private val prefs = context.getSharedPreferences("bandCourse", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val directory = File(context.cacheDir, "watchfaces")
    private val remote = CourseRemote()
    @Volatile private var lastUse = 0L
    /** Text der Musik-Ansicht gleich noch einmal schicken. */
    @Volatile private var resend = false

    val course = BandCourse(
        saved = prefs.getString("state", null)?.let { runCatching { json.decodeFromString(BandCourse.Saved.serializer(), it) }.getOrNull() } ?: BandCourse.Saved(),
        save = { prefs.edit().putString("state", json.encodeToString(BandCourse.Saved.serializer(), it)).apply() },
        send = { BandDisplayService.broadcast(context, it) },
        share = ::share,
        unshare = ::unshare,
        log = { c.recordingLog.add("BAND", it) },
    )

    /** Schalter an und das Band im Modus „Anzeige“. */
    private val enabled get() = c.settings.source.value.let { it.bandDisplay && it.bandCourse }

    val transferring: Boolean get() = course.transferring
    fun page() = course.page()

    fun input(input: com.greg.skitracker.core.band.CourseInput) { used(); course.input(input) }
    fun select(drill: Drill, part: Int = 0) { used(); course.select(drill, part) }

    /** Der Schalter im Kurs. [drill]: von einer Übung aus eingeschaltet, dann gleich diese. */
    fun setOn(on: Boolean, drill: Drill? = null) {
        if (on) {
            if (drill != null) select(drill)
            else if (!course.hasSelection) SnowboardCourse.next(c.settings.learn.value.mastered)?.let { select(it) }
        }
        c.settings.updateSource { it.copy(bandCourse = on) }
        if (on) resume()
    }

    /** Startet den Dienst, wenn der Kurs an ist (nur bei offener App erlaubt). */
    fun resume() {
        if (!enabled) return
        used()
        course.turn(true)
        BandCourseForegroundService.start(context)
    }

    private fun used() { lastUse = SystemClock.elapsedRealtime() }

    /** Läuft, bis der Kurs aus ist und das Band wieder die normale Anzeige zeigt. */
    suspend fun run() = coroutineScope {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val event = intent.getStringExtra("event") ?: return
                @Suppress("DEPRECATION") val value = intent.extras?.get("value")?.toString()
                course.onEvent(event, value)
                // Während eines Skitags gehören die Tasten der Anzeige (BandDisplayService)
                if (!c.bandDisplay.status.value.sending && course.isOn) {
                    remote.input(event, value, alone = true)?.let(::input)
                    resend = true
                }
            }
        }
        // Gadgetbridge IMU ist eine fremde App, deshalb „exported“
        ContextCompat.registerReceiver(context, receiver, IntentFilter(BandDisplayService.EVENT), ContextCompat.RECEIVER_EXPORTED)
        used()
        val switch = launch { c.settings.source.map { it.bandDisplay && it.bandCourse }.distinctUntilChanged().collect { course.turn(it) } }
        course.setGoofy(c.settings.learn.value.goofy)
        val stance = launch { c.settings.learn.map { it.goofy }.distinctUntilChanged().collect { course.setGoofy(it) } }
        val music = launch { showMusic() }
        try {
            course.turn(enabled)
            do course.run() while (course.isOn)
        } finally {
            context.unregisterReceiver(receiver)
            switch.cancelAndJoin(); stance.cancelAndJoin(); music.cancelAndJoin()
        }
    }

    /** Ohne laufenden Skitag zeigt die Musik-Ansicht nur die Übung: bei Änderung und alle 30 s, damit sie nicht nach 2 min verschwindet. */
    private suspend fun showMusic() {
        var shown: Any? = null
        var at = 0L
        while (true) {
            val now = SystemClock.elapsedRealtime()
            if (c.tracking.isRecording) lastUse = now
            if (course.isOn && now - lastUse > IDLE_LIMIT) {
                c.recordingLog.add("BAND", "Kurs am Band nach 3 Stunden ohne Eingabe ausgeschaltet")
                c.settings.updateSource { it.copy(bandCourse = false) }
            }
            val page = page()
            if (page != null && !transferring && !c.bandDisplay.status.value.sending) {
                if (page != shown || resend || now - at > REFRESH) {
                    resend = false; shown = page; at = now
                    BandDisplayService.broadcast(context, remote.music(page))
                }
            } else shown = null
            delay(500)
        }
    }

    /** Assets kann ein FileProvider nicht weitergeben, deshalb liegt die Datei kurz im Cache. */
    private suspend fun share(file: String): String? = withContext(Dispatchers.IO) {
        try {
            directory.deleteRecursively()
            directory.mkdirs()
            val target = File(directory, "$file.hwt")
            context.assets.open("band/$file.hwt").use { from -> target.outputStream().use { from.copyTo(it) } }
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", target)
            context.grantUriPermission(BandDisplayService.PACKAGE, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            uri.toString()
        } catch (e: Exception) {
            c.recordingLog.add("BAND", "Zifferblatt $file: ${e.message ?: e}")
            null
        }
    }

    private fun unshare(uri: String) {
        runCatching { context.revokeUriPermission(BandDisplayService.PACKAGE, android.net.Uri.parse(uri), Intent.FLAG_GRANT_READ_URI_PERMISSION) }
    }

    private companion object {
        const val REFRESH = 30_000L
        /** Vergessen auszuschalten: spart den Akku von Handy und Band. */
        const val IDLE_LIMIT = 3 * 60 * 60 * 1000L
    }
}
