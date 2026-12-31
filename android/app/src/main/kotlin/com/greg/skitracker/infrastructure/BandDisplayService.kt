package com.greg.skitracker.infrastructure

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat
import com.greg.skitracker.app.AppContainer
import com.greg.skitracker.core.band.BandDisplay
import com.greg.skitracker.core.band.BandValues
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.features.mountain.instruction
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.sin

/**
 * Anzeigemodus des Huawei Bands: schickt die Live-Werte per Broadcast an „Gadgetbridge IMU“ auf diesem Handy und nimmt die
 * Tasten der Musik-Ansicht entgegen. Was wann gesendet wird, entscheidet [BandDisplay] in `:core`.
 */
class BandDisplayService(private val context: Context, private val c: AppContainer) {
    data class Status(val sending: Boolean = false, val testing: Boolean = false, /** Letzte Eingabe vom Band. */ val lastInput: String? = null)

    private val _status = MutableStateFlow(Status())
    val status: StateFlow<Status> = _status.asStateFlow()

    val isInstalled: Boolean get() = runCatching { context.packageManager.getPackageInfo(PACKAGE, 0) }.isSuccess

    /** Zeigt die laufende Aufzeichnung, bis die Coroutine endet. */
    suspend fun run() = send(testing = false) { recordingValues() }

    /** Eine Minute erfundene Werte (Abfahrt, Lift, Pause), um Zifferblatt und Tasten zu Hause zu prüfen. */
    suspend fun test() {
        val start = System.currentTimeMillis() / 1000.0
        send(testing = true, until = start + TEST_DURATION) { testValues(System.currentTimeMillis() / 1000.0 - start) }
    }

    private suspend fun send(testing: Boolean, until: Double = Double.POSITIVE_INFINITY, values: () -> BandValues?) {
        val display = BandDisplay()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val event = intent.getStringExtra("event") ?: return
                // Lauter/Leiser kommen als Zahl, alles andere als Text
                @Suppress("DEPRECATION") val value = intent.extras?.get("value")?.toString()
                if (!event.startsWith("watchface")) _status.value = _status.value.copy(lastInput = describe(event, value))
                if (event.startsWith("watchface")) return   // gehört dem Snowboard-Kurs
                display.courseInput(event, value)?.let {
                    c.bandCourse.input(it)
                    display.course(c.bandCourse.page())?.let(::broadcast)
                    return
                }
                if (event == "button") display.button(value)?.let(::broadcast)
            }
        }
        // Gadgetbridge IMU ist eine fremde App, deshalb „exported“. Mehr als umblättern kann ein fremder Absender nicht.
        ContextCompat.registerReceiver(context, receiver, IntentFilter(EVENT), ContextCompat.RECEIVER_EXPORTED)
        _status.value = Status(sending = true, testing = testing)
        c.recordingLog.add("BAND", if (testing) "Anzeige-Test gestartet" else "Anzeige am Handgelenk an")
        var failed = false
        try {
            while (System.currentTimeMillis() / 1000.0 < until) {
                try {
                    values()?.let { v -> display.tick(v.copy(course = c.bandCourse.page())).forEach(::broadcast) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {   // das Band darf die Aufzeichnung nie stören
                    if (!failed) c.recordingLog.add("BAND", "Anzeige: ${e.message ?: e}")
                    failed = true
                }
                delay(1_000)
            }
        } finally {
            context.unregisterReceiver(receiver)
            // Startet während des Tests ein Skitag, sendet der schon: Dann nichts mehr ändern
            if (_status.value.testing == testing) _status.value = _status.value.copy(sending = false, testing = false)
            withContext(NonCancellable) {
                repeat(BandDisplay.READY_COUNT) { i ->
                    if (i > 0) delay(1_000)
                    if (!_status.value.sending) display.ready().forEach(::broadcast)
                }
            }
        }
    }

    /** Während ein Zifferblatt übertragen wird, stören andere Werte. */
    private fun broadcast(extras: Map<String, Any>) { if (!c.bandCourse.transferring) broadcast(context, extras) }

    private fun recordingValues(): BandValues? {
        val v = c.tracking.bandValues(live = c.settings.source.value.replayFileName == null) ?: return null
        // Nur die gespeicherte Vorhersage: Beim Aufzeichnen fragt das Band nie das Netz
        val temperature = c.weather.weather.value?.temperature(System.currentTimeMillis() / 1000.0, v.altitude)
        return v.copy(temperature = temperature, place = v.place?.let { c.defaultResort?.titleForGroup(it) } ?: position(v), phoneBattery = c.deviceState().first, navigation = navigation())
    }

    /** Weder auf einer Piste noch sicher in einem Lift: der Ort in Worten, ohne Netz. */
    private fun position(v: BandValues): String? = c.tracking.latestLocation()?.first?.coordinate
        ?.let { c.emergencyLocator?.place(it)?.short(inLift = v.activity == BandValues.Activity.LIFT) }

    /** Wie der Kasten auf der Karte (`NavigationBanner`): nächster Schritt und Restweg. */
    private fun navigation(): BandValues.Navigation? {
        val s = c.navigation.state.value
        val route = s.route ?: return null
        val p = s.progress
        if (p?.arrived == true) return BandValues.Navigation("Angekommen", route.goalTitle)
        val current = route.steps.getOrNull(p?.stepIndex ?: 0) ?: route.steps.firstOrNull()
        val next = p?.let { route.steps.getOrNull(it.stepIndex + 1) }
        val step = next ?: current ?: return null
        val ahead = p?.toNext?.takeIf { next != null }?.let { Format.distance(it) + ": " } ?: ""
        return BandValues.Navigation("$ahead${step.instruction} ${step.title}", "Noch ${Format.distance(p?.remaining ?: route.distance)} bis ${route.goalTitle}")
    }

    private fun testValues(t: Double): BandValues {
        val run = Segment(SegmentKind.RUN, 0.0, 192.0, 0, 1, distance = 2_140.0, descent = 430.0, maxSpeed = 62 / 3.6)
        val v = BandValues(
            BandValues.Activity.RUN, topSpeed = 68 / 3.6, distance = 24_300.0, descent = 5_230.0, runs = 8, run = run, altitude = 2_432.0, temperature = -7.0,
            place = "Testpiste 1", phoneBattery = c.deviceState().first,
        )
        return when {
            t < 25 -> v.copy(speed = (35 + 25 * sin(t * 2 * PI / 12)) / 3.6)
            t < 45 -> v.copy(activity = BandValues.Activity.LIFT, speed = 18 / 3.6, liftFraction = (t - 25) / 20, place = "Testlift")
            else -> v.copy(activity = BandValues.Activity.PAUSE, place = "Bei der Talstation Testlift")
        }
    }

    private fun describe(event: String, value: String?): String = when (event) {
        "button" -> when (value) { "next" -> "Vor"; "previous" -> "Zurück"; "play", "pause" -> "Play/Pause"; else -> value ?: event }
        "volume" -> "Lautstärke $value"
        else -> "$event ${value.orEmpty()} (ohne Funktion)"
    }.take(60)

    companion object {
        const val PACKAGE = "nodomain.freeyourgadget.gadgetbridge.imu"
        const val EVENT = "$PACKAGE.BAND_EVENT"
        const val TEST_DURATION = 60.0

        /** Ein Broadcast an Gadgetbridge IMU. */
        fun broadcast(context: Context, extras: Map<String, Any>) {
            val i = Intent("$PACKAGE.LIVE_VALUES").setPackage(PACKAGE).addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            for ((key, value) in extras) when (value) {
                is Int -> i.putExtra(key, value)
                is Boolean -> i.putExtra(key, value)
                else -> i.putExtra(key, value.toString())
            }
            context.sendBroadcast(i)
        }
    }
}
