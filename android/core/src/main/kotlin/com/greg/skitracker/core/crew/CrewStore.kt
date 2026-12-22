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
import java.util.UUID

/**
 * Der Teil der Crew ohne Server (wie `CrewStore.swift`, live: [CrewLive]): dein Profil (Name, Farbe), importierte Crew-Karten deiner Freunde
 * und der Beispielfreund „Alex“, der live mitfährt. Gespeichert als `crew.json`.
 */
class CrewStore(private val file: File?, private val scope: CoroutineScope, private val now: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    @Serializable
    data class State(
        val myName: String = "Ich",
        val myColor: String = PALETTE[0],
        val showDemoFriend: Boolean = true,
        val friends: List<CrewCard> = emptyList(),
        /** Feste ID deiner eigenen Karte, damit Freunde dich beim nächsten Import wiedererkennen. */
        val myID: String = UUID.randomUUID().toString().uppercase(),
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
    /** Name oder Farbe geändert. */
    var onProfileChanged: (() -> Unit)? = null

    val demoLoopPistes: List<String> get() = demo?.pisteKeys ?: emptyList()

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
    fun setShowDemoFriend(on: Boolean) = update { it.copy(showDemoFriend = on) }

    /** Karte eines Freunds importieren (ersetzt einen älteren Stand desselben Freunds). */
    fun importCard(data: ByteArray): CrewCard {
        val card = CrewCard.decode(data).copy(isDemo = false)
        update { s ->
            val list = s.friends.toMutableList()
            val i = list.indexOfFirst { it.id == card.id }
            if (i >= 0) list[i] = card else list += card
            s.copy(friends = list)
        }
        return card
    }

    fun remove(card: CrewCard) = update { s -> s.copy(friends = s.friends.filter { it.id != card.id }) }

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
        val PALETTE = listOf("#3A5BF0", "#0E9F73", "#D9363E", "#14182E", "#E0459B", "#7A5CFF")
        private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }
    }
}
