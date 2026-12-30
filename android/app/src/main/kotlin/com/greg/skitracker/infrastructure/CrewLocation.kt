package com.greg.skitracker.infrastructure

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationListener
import android.location.LocationManager
import android.os.Looper
import androidx.core.content.ContextCompat
import com.greg.skitracker.core.crew.CrewLive
import com.greg.skitracker.core.crew.CrewPosition
import com.greg.skitracker.core.crew.CrewProfile
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.analysis.SkiSeason
import com.greg.skitracker.core.crew.CrewStats
import com.greg.skitracker.core.crew.CrewStore
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.session.TrackingSession

/**
 * Verbindet die Freunde mit der App: eigene Position aus der Aufzeichnung oder, mit offener Karte, direkt vom GPS.
 * Nie aus einem Replay, das wäre ein falscher Ort.
 */
class CrewLocation(
    private val context: Context,
    private val crew: CrewStore,
    private val live: CrewLive,
    private val tracking: TrackingSession,
    private val isReplay: () -> Boolean,
) {
    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val listener = LocationListener { reading = LiveLocationSource.reading(it) }
    @Volatile private var reading: LocationReading? = null
    private var listening = false

    var isUIVisible = false
        set(value) { field = value; update() }

    init {
        live.profile = { crew.state.value.let { CrewProfile.of(it.myName, it.myColor, stats = if (it.sharesStats) ownStats() else null) } }
        live.isRecording = { tracking.isRecording && !isReplay() }
        live.currentPosition = { position() }
        tracking.onHeartbeat = { live.tick() }
        crew.onShownChanged = { update() }
        crew.onProfileChanged = { live.profileChanged() }
    }

    /** Ansicht mit Freunden auf/zu, App sichtbar/unsichtbar, Freunde oder „unsichtbar“ geändert. */
    @SuppressLint("MissingPermission")
    @Synchronized
    fun update() {
        val watching = crew.isShown && isUIVisible
        live.isWatching = watching
        val s = live.state.value
        val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val needed = watching && s.hasFriends && !s.isHidden && granted
        if (needed == listening) return
        listening = needed
        if (needed) {
            runCatching { manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, 5_000L, 5f, listener, Looper.getMainLooper()) }
                .onFailure { listening = false }
        } else {
            manager.removeUpdates(listener)
        }
    }

    /** Eigene Werte samt laufender Aufzeichnung (wie `ownCrewStats` auf iOS). Ein Replay oder der Testmodus Gehen zählt nicht. */
    fun ownStats(): CrewStats? {
        val stored = crew.state.value.stats
        val l = tracking.live.value
        if (!l.isRecording || isReplay() || l.mode != TrackingMode.SKI) return stored
        val m = l.metrics
        val now = System.currentTimeMillis() / 1000.0
        return (stored ?: CrewStats(SkiSeason.containing(now).startYear))
            .addingLive(m.startDate ?: now, l.summary.runs.size, m.descent, m.distance, l.topSpeed)
    }

    /** Letzter bekannter eigener Ort (für „Treffpunkt bei mir“). */
    fun lastPoint() = reading?.coordinate

    private fun position(): CrewPosition? {
        val now = System.currentTimeMillis() / 1000.0
        if (!isReplay()) tracking.unansweredFallPlace()?.let { (point, fall) -> return CrewPosition.of(now, point, 0.0, CrewPosition.IDLE, fall) }
        val recorded = if (isReplay()) null else tracking.latestLocation()
        if (recorded != null) {
            val (r, state) = recorded
            // Im Stehen (Hütte) wird das GPS gedrosselt; der letzte Ort stimmt dann weiter.
            val resting = state == PowerPolicy.State.STATIONARY
            if (r.horizontalAccuracy > MAX_ACCURACY || now - r.timestamp > (if (resting) 7200.0 else MAX_AGE)) return null
            val speed = if (resting) 0.0 else r.speed ?: 0.0
            val activity = if (state == PowerPolicy.State.LIFT) CrewPosition.LIFT else activity(speed)
            return CrewPosition.of(if (resting) now else r.timestamp, r.coordinate, speed, activity, tracking.unansweredFall())
        }
        val r = reading ?: return null
        if (r.horizontalAccuracy > MAX_ACCURACY || now - r.timestamp > MAX_AGE) return null
        return CrewPosition.of(r.timestamp, r.coordinate, r.speed ?: 0.0, activity(r.speed ?: 0.0))
    }

    private fun activity(speed: Double) = if (speed >= 1.5) CrewPosition.RUN else CrewPosition.IDLE

    private companion object {
        const val MAX_ACCURACY = 200.0
        const val MAX_AGE = 120.0
    }
}
