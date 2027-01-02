package com.greg.skitracker.infrastructure

import android.content.Context
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.power.AutomationSettings
import com.greg.skitracker.core.power.BatteryStats
import com.greg.skitracker.core.power.PowerSettings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Quelle und Modus der Aufzeichnung (wie `TrackingSourceSettings` auf iOS). */
@Serializable
data class SourceSettings(
    /** Dateiname eines Replays oder null für Live-Sensoren. */
    val replayFileName: String? = null,
    /** Abspieltempo; 0 = sofort. */
    val replaySpeed: Double = 60.0,
    /** Rohdaten echter Aufzeichnungen als Replay mitschreiben. */
    val recordRawData: Boolean = true,
    /** Testmodus Gehen: Schwellwerte für Gehtempo. */
    val walkingTest: Boolean = false,
    /** Band-Test: ein Huawei Band am Bein mit aufzeichnen (über „Gadgetbridge IMU“); gilt mit dem Profil „Maximal“. */
    val bandTest: Boolean = false,
    /** Huawei Band am Handgelenk als Anzeige der Live-Werte. Schließt [bandTest] aus: Am Arm sagen die Sensordaten wenig. */
    val bandDisplay: Boolean = false,
    /** Snowboard-Kurs: Animation der gewählten Übung als Zifferblatt aufs Band laden. Wirkt nur mit [bandDisplay]. */
    val bandCourse: Boolean = false,
    /** Band-Test: Das Display zeigt nach hinten, vorne und hinten sind vertauscht. */
    val bandFlipped: Boolean = false,
    /** Karte: Online-Details außerhalb der Offline-Daten. */
    val mapOnlineDetail: Boolean = true,
    /** Das Barometer dieses Handys hat zuletzt nicht reagiert; die nächste Aufnahme beginnt mit GPS-Höhe. */
    val barometerSuspect: Boolean = false,
    /** Barometer benutzen. Standard aus (Gregs Wunsch vom 24.12.2026): Höhe nur aus dem GPS, wie auf Handys ohne Barometer. */
    val usesBarometer: Boolean = false,
    /** Sonne auf Karte und Pistenplan zeigen. */
    val mapSun: Boolean = true,
    /** Wolken und Nebel zählen bei den sonnigen Pisten mit. */
    val sunWeather: Boolean = true,
    /** Hütten und Restaurants auf der Karte zeigen. */
    val mapHuts: Boolean = true,
    /** WCs auf der Karte zeigen. */
    val mapToilets: Boolean = true,
    /** Sportart der Dateien für Strava: Snowboard statt Ski. */
    val stravaSnowboard: Boolean = false,
)

/** Snowboard lernen: welche Übungen sitzen und welcher Fuß vorne ist. */
@Serializable
data class LearnSettings(
    /** `Drill.id` der Übungen, die der Nutzer abgehakt hat. */
    val mastered: Set<String> = emptySet(),
    /** Rechter Fuß vorne; die Animationen werden dann gespiegelt. */
    val goofy: Boolean = false,
)

/** Deine Ferienwohnung: Marker auf der Karte und Haltestelle im Busplan. Nur auf diesem Handy, nicht im Backup und nie an Freunde. */
@Serializable
data class HomeSettings(
    /** So eingegeben, leer = über den Standort oder auf der Karte gesetzt. */
    val address: String = "",
    val latitude: Double? = null,
    val longitude: Double? = null,
    /** Selbst gewählte Haltestelle daheim, null = die nächste zur Wohnung. */
    val stop: String? = null,
    /** Selbst gewählte Haltestelle am Skigebiet, null = Vorschlag aus dem Plan. */
    val valleyStop: String? = null,
) {
    val point: GeoPoint? get() = if (latitude != null && longitude != null) GeoPoint(latitude, longitude) else null
}

/**
 * Alle Einstellungen (SharedPreferences, je Gruppe ein JSON wie die UserDefaults-Schlüssel auf iOS)
 * als StateFlow, damit Compose Änderungen sofort sieht.
 */
class SettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }

    private fun <T> load(key: String, serializer: KSerializer<T>, default: T): T =
        prefs.getString(key, null)?.let { runCatching { json.decodeFromString(serializer, it) }.getOrNull() } ?: default

    private fun <T> save(key: String, serializer: KSerializer<T>, value: T) {
        prefs.edit().putString(key, json.encodeToString(serializer, value)).apply()
    }

    private val _power = MutableStateFlow(load(POWER, PowerSettings.serializer(), PowerSettings.standard))
    private val _automation = MutableStateFlow(load(AUTOMATION, AutomationSettings.serializer(), AutomationSettings.standard))
    private val _battery = MutableStateFlow(load(BATTERY, BatteryStats.serializer(), BatteryStats()))
    private val _source = MutableStateFlow(load(SOURCE, SourceSettings.serializer(), SourceSettings()))
    private val _learn = MutableStateFlow(load(LEARN, LearnSettings.serializer(), LearnSettings()))

    private val _home = MutableStateFlow(load(HOME, HomeSettings.serializer(), HomeSettings()))

    val power: StateFlow<PowerSettings> = _power.asStateFlow()
    val automation: StateFlow<AutomationSettings> = _automation.asStateFlow()
    val battery: StateFlow<BatteryStats> = _battery.asStateFlow()
    val source: StateFlow<SourceSettings> = _source.asStateFlow()
    val learn: StateFlow<LearnSettings> = _learn.asStateFlow()

    val home: StateFlow<HomeSettings> = _home.asStateFlow()

    fun updateHome(f: (HomeSettings) -> HomeSettings) {
        _home.value = f(_home.value); save(HOME, HomeSettings.serializer(), _home.value)
    }

    fun updateLearn(f: (LearnSettings) -> LearnSettings) {
        _learn.value = f(_learn.value); save(LEARN, LearnSettings.serializer(), _learn.value)
    }

    fun updatePower(f: (PowerSettings) -> PowerSettings) {
        _power.value = f(_power.value); save(POWER, PowerSettings.serializer(), _power.value)
    }

    fun updateAutomation(f: (AutomationSettings) -> AutomationSettings) {
        _automation.value = f(_automation.value); save(AUTOMATION, AutomationSettings.serializer(), _automation.value)
    }

    fun updateBattery(f: (BatteryStats) -> BatteryStats) {
        _battery.value = f(_battery.value); save(BATTERY, BatteryStats.serializer(), _battery.value)
    }

    fun updateSource(f: (SourceSettings) -> SourceSettings) {
        _source.value = f(_source.value); save(SOURCE, SourceSettings.serializer(), _source.value)
    }

    companion object {
        private const val POWER = "powerSettings"
        private const val AUTOMATION = "automationSettings"
        private const val BATTERY = "batteryStats"
        private const val HOME = "homeSettings"
        private const val LEARN = "learnSettings"
        private const val SOURCE = "sourceSettings"
    }
}
