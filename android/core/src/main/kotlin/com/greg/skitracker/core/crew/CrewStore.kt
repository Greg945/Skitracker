package com.greg.skitracker.core.crew

import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.routing.SkiNetwork
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File

/**
 * Du für deine Freunde (wie `CrewStore.swift`): Name, Farbe, eigene Werte für dein Profil und der Beispielfreund „Alex“,
 * der live mitfährt. Freunde kommen aus [CrewLive]. Gespeichert als `crew.json`.
 */
class CrewStore(private val file: File?, private val scope: CoroutineScope, private val now: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    @Serializable
    data class State(
        val myName: String = "Ich",
        val myColor: String = PALETTE[0],
        val showDemoFriend: Boolean = true,
        /** Bewusst gewählt: Beispielfreund an oder aus. null = von selbst (an, bis man echte Freunde hat). */
        val demoChoice: Boolean? = null,
        /** Deine Werte aus gespeicherten Skitagen, gemerkt für Abgleiche gleich nach dem Start. */
        val stats: CrewStats? = null,
        /** Ob deine Freunde deine Werte sehen. */
        val sharesStats: Boolean = true,
        /** Ob deine Freunde dein Profilbild sehen. */
        val sharesPhoto: Boolean = true,
    )

    private val _state = MutableStateFlow(load())
    val state: StateFlow<State> = _state.asStateFlow()

    private val _demoPosition = MutableStateFlow<DemoFriend.Position?>(null)
    /** Live-Position des Beispielfreunds (alle paar Sekunden neu, solange eine Ansicht ihn zeigt). */
    val demoPosition: StateFlow<DemoFriend.Position?> = _demoPosition.asStateFlow()

    @Volatile private var demo: DemoFriend? = null
    private var ticker: Job? = null
    private var users = 0
    /** Ob gerade eine Ansicht Freunde zeigt (Karte, Pistenplan, Crew). */
    val isShown: Boolean @Synchronized get() = users > 0
    var onShownChanged: (() -> Unit)? = null
    /** Name, Farbe oder eigene Werte geändert. */
    var onProfileChanged: (() -> Unit)? = null
    /** Teilen des Profilbilds umgeschaltet. */
    var onPhotoChanged: (() -> Unit)? = null

    private fun load(): State {
        val f = file ?: return State()
        return runCatching { json.decodeFromString(State.serializer(), f.readText()) }.getOrNull()
            ?: State().also { s -> runCatching { save(s) } }
    }

    private fun save(s: State) {
        val f = file ?: return
        f.parentFile?.mkdirs()
        val tmp = File(f.parentFile, f.name + ".tmp")
        tmp.writeText(json.encodeToString(State.serializer(), s))
        // renameTo überschreibt unter Windows keine vorhandene Datei (JVM-Tests); move mit REPLACE_EXISTING schon.
        java.nio.file.Files.move(tmp.toPath(), f.toPath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING)
    }

    private fun update(f: (State) -> State) {
        val s = f(_state.value)
        _state.value = s
        runCatching { save(s) }
    }

    fun setName(name: String) { update { it.copy(myName = name) }; onProfileChanged?.invoke() }
    fun setColor(color: String) { update { it.copy(myColor = color) }; onProfileChanged?.invoke() }
    fun setShowDemoFriend(on: Boolean) = update { it.copy(showDemoFriend = on, demoChoice = on) }

    /** Ob der Beispielfreund mitfährt: wie gewählt, sonst nur ohne echte Freunde (wie iOS 4.0). */
    fun showsDemo(hasFriends: Boolean): Boolean = _state.value.demoChoice ?: !hasFriends

    fun setStats(stats: CrewStats?) {
        if (stats == _state.value.stats) return
        update { it.copy(stats = stats) }
        onProfileChanged?.invoke()
    }

    fun setSharesStats(on: Boolean) { update { it.copy(sharesStats = on) }; onProfileChanged?.invoke() }

    fun setSharesPhoto(on: Boolean) { update { it.copy(sharesPhoto = on) }; onPhotoChanged?.invoke() }

    /** Beispielfreund für ein Skigebiet aufbauen (Routenplanung, im Hintergrund aufrufen). */
    fun prepareDemo(network: SkiNetwork, resort: Resort) {
        if (demo != null) return
        val built = DemoFriend(network, resort)
        demo = built
        _demoPosition.value = built.position(now())
    }

    /** Position des Beispielfreunds regelmäßig neu berechnen, solange eine Karte ihn zeigt. */
    fun startLive() {
        synchronized(this) {
            users++
            if (ticker == null) ticker = scope.launch {
                while (isActive) {
                    demo?.let { _demoPosition.value = it.position(now()) }
                    delay(3_000)
                }
            }
        }
        onShownChanged?.invoke()
    }

    fun stopLive() {
        synchronized(this) {
            users = maxOf(0, users - 1)
            if (users == 0) { ticker?.cancel(); ticker = null }
        }
        onShownChanged?.invoke()
    }

    companion object {
        val PALETTE = listOf("#3F6F9E", "#1C5247", "#D42A34", "#14284F", "#A51A28", "#4B3A6B")
        private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }
    }
}
