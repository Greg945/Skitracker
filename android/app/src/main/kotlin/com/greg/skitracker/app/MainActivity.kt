package com.greg.skitracker.app

import android.graphics.Color
import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.SkitrackerTheme
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val permissionRequest = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { result ->
        if (pendingStart && result[Manifest.permission.ACCESS_FINE_LOCATION] == true) container.startDay()
        pendingStart = false
        container.crewLocation.update()
    }
    private var pendingStart = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Die App ist immer hell, auch wenn das Handy dunkel eingestellt ist: dunkle Symbole in der Statusleiste
        enableEdgeToEdge(statusBarStyle = SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT))
        setContent {
            SkitrackerTheme {
                RootScreen()
            }
        }
        handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    override fun onStart() {
        super.onStart()
        container.tracking.isUIVisible = true
        container.crewLocation.isUIVisible = true
        container.checkStorage()
        container.appBecameActive()
        container.bandCourse.resume()
    }

    override fun onStop() {
        super.onStop()
        // Im Hintergrund keine UI-Updates (Akku), aber sofort speichern.
        container.tracking.isUIVisible = false
        container.crewLocation.isUIVisible = false
        container.tracking.flush()
    }

    /** Kurzbefehle (lange auf das App-Symbol drücken) und Mitteilungen. */
    private fun handle(intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_SEND -> if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
                androidx.core.content.IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, android.net.Uri::class.java)?.let { openClip(it) }
            }
            // Einladungslink aus dem Browser (skitracker://join#…). Aus der App-Übersicht kommt der alte Link nochmal: überspringen.
            Intent.ACTION_VIEW -> if (intent.data?.scheme == "content") {
                if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) intent.data?.let { openClip(it) }
            } else if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0 && container.crewLive.open(intent.dataString ?: "")) {
                container.router.tab = AppTab.Profile
                container.router.profilePage = ProfilePage.FRIENDS
            }
            ACTION_OPEN_CLIP -> container.router.openedClip = intent.getStringExtra(com.greg.skitracker.services.Notifications.EXTRA_CLIP)
            ACTION_START_DAY -> requestStart()
            ACTION_EMERGENCY -> container.router.showsEmergency = true
            ACTION_STOP_DAY -> {
                if (container.tracking.isRecording) {
                    container.finishDay { Toast.makeText(applicationContext, "Skitag gespeichert", Toast.LENGTH_SHORT).show() }
                }
            }
            ACTION_DAY_STATUS -> {
                val live = container.tracking.live.value
                val text = if (live.isRecording) {
                    "${Format.runs(live.summary.runs.size)}, ${Format.altitude(live.skiDescent)} Tiefenmeter, " +
                        "schnellste ${Format.speed(live.topSpeed)}"
                } else "Gerade läuft kein Skitag."
                Toast.makeText(this, text, Toast.LENGTH_LONG).show()
            }
            ACTION_LAST_RUN -> {   // wie der Siri-Kurzbefehl auf iOS 4.38: anzeigen und vorlesen
                val live = container.tracking.live.value
                val text = if (live.isRecording) com.greg.skitracker.core.analysis.RunAnnouncement.lastFinished(live.segments) ?: "Heute noch keine fertige Abfahrt."
                    else "Gerade läuft kein Skitag."
                Toast.makeText(this, text, Toast.LENGTH_LONG).show()
                container.navigation.announce(text)
            }
        }
        intent?.action = null
    }

    /** Clip der KI-Technikanalyse aus einer anderen App. */
    private fun openClip(uri: android.net.Uri) {
        lifecycleScope.launch {
            try {
                container.router.openedClip = container.coach.open(uri).id
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                val text = (e as? com.greg.skitracker.core.coach.ClipFile.Broken)?.message ?: "Die Datei lässt sich nicht öffnen."
                Toast.makeText(applicationContext, text, Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun granted(p: String) = ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    /** Skitag starten; fragt vorher nach Standort und Mitteilungen, wenn nötig. */
    fun requestStart() {
        if (container.tracking.isRecording) return
        val missing = buildList {
            if (!granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
                add(Manifest.permission.ACCESS_FINE_LOCATION)
                add(Manifest.permission.ACCESS_COARSE_LOCATION)
            }
            if (Build.VERSION.SDK_INT >= 33 && !granted(Manifest.permission.POST_NOTIFICATIONS)) {
                add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        // Replays brauchen keinen Standort.
        val usesReplay = container.settings.source.value.replayFileName != null
        if (usesReplay || granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            container.startDay()
            if (missing.isNotEmpty()) permissionRequest.launch(missing.toTypedArray())   // nur Mitteilungen
        } else {
            pendingStart = true
            permissionRequest.launch(missing.toTypedArray())
        }
    }

    /** Wer Freunde hat, teilt mit offener Karte auch ohne laufenden Skitag seine Position. */
    fun requestLocationForFriends() {
        if (!granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            permissionRequest.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
        }
    }

    /** Hintergrund-Standort (für den Auto-Start); Android fragt das getrennt und erst nach dem normalen Standort. */
    fun requestBackgroundLocation() {
        if (!granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            permissionRequest.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
        } else if (!granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION)) {
            permissionRequest.launch(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
        }
    }

    companion object {
        const val ACTION_START_DAY = "com.greg.skitracker.START_DAY"
        const val ACTION_STOP_DAY = "com.greg.skitracker.STOP_DAY"
        const val ACTION_DAY_STATUS = "com.greg.skitracker.DAY_STATUS"
        const val ACTION_EMERGENCY = "com.greg.skitracker.EMERGENCY"
        const val ACTION_OPEN_CLIP = "com.greg.skitracker.OPEN_CLIP"
        const val ACTION_LAST_RUN = "com.greg.skitracker.LAST_RUN"
    }
}
