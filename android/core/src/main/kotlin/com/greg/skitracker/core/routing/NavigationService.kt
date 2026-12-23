package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Navigation auf der Piste (wie `NavigationService.swift`): Netz einmal aufbauen, Route planen, unterwegs den
 * Fortschritt halten und bei mehr als [OFF_ROUTE_LIMIT] Abstand neu planen. Komplett offline.
 */
class NavigationService(
    private val scope: CoroutineScope,
    initialAbility: SkiNetwork.Ability = SkiNetwork.Ability.INTERMEDIATE,
    /** Speichert das gewählte Können. */
    private val saveAbility: (SkiNetwork.Ability) -> Unit = {},
) {
    data class State(
        val ability: SkiNetwork.Ability,
        val route: SkiRoute? = null,
        val goalKey: String? = null,
        val progress: SkiRoute.Progress? = null,
        /** Zählt hoch bei jedem neuen Schritt und kurz vor einer Abzweigung (für Vibration). */
        val cue: Int = 0,
        /** Zählt hoch bei jeder Neuplanung. */
        val reroutes: Int = 0,
    ) {
        val isActive: Boolean get() = route != null
    }

    private val _state = MutableStateFlow(State(initialAbility))
    val state: StateFlow<State> = _state.asStateFlow()

    @Volatile var network: SkiNetwork? = null
        private set
    private var resort: Resort? = null
    private var building: Deferred<SkiNetwork>? = null
    private var lastCueStep = -1
    private var cuedAhead = false
    private var rerouting = false
    /** Zählt hoch, wenn jemand eine Route startet oder beendet. */
    @Volatile private var startCount = 0

    fun setAbility(a: SkiNetwork.Ability) {
        _state.value = _state.value.copy(ability = a)
        saveAbility(a)
    }

    /** Netz im Hintergrund aufbauen (einmal je Skigebiet). */
    suspend fun prepare(resort: Resort): SkiNetwork {
        network?.let { if (this.resort?.id == resort.id) return it }
        this.resort = resort
        val task = synchronized(this) { building ?: scope.async(Dispatchers.Default) { SkiNetwork(resort) }.also { building = it } }
        val net = task.await()
        network = net
        building = null
        return net
    }

    /** Nur planen, ohne zu starten (Vorschau im Berg-Tab). */
    suspend fun preview(key: String, start: GeoPoint, resort: Resort): SkiRoute? {
        val net = prepare(resort)
        val ability = _state.value.ability
        return withContext(Dispatchers.Default) {
            net.route(start, net.goalNodes(key), ability)?.let { SkiRoute(it, resort, resort.titleForGroup(key)) }
        }
    }

    /** Route planen und starten. false, wenn es keinen Weg gibt. */
    suspend fun navigate(key: String, start: GeoPoint, resort: Resort): Boolean {
        val route = preview(key, start, resort) ?: return false
        start(route, key, start)
        return true
    }

    fun start(route: SkiRoute, goalKey: String, location: GeoPoint?) {
        startCount++
        lastCueStep = -1
        cuedAhead = false
        val s = _state.value
        _state.value = s.copy(route = route, goalKey = goalKey, progress = location?.let { route.progress(it) }, cue = s.cue + 1)
    }

    fun stop() {
        startCount++
        _state.value = _state.value.copy(route = null, goalKey = null, progress = null)
    }

    /** Neuer Standort: Fortschritt, Hinweise, bei Bedarf neu planen. */
    fun update(location: GeoPoint) {
        val s = _state.value
        val route = s.route ?: return
        val resort = resort ?: return
        // Außerhalb des Skigebiets (z. B. daheim) kein Fortschritt und kein Neuplanen: sonst springt die Anzeige
        // auf den nächstgelegenen Routenpunkt (oft das Ziel) und jede Messung plant neu.
        if (!resort.manifest.contains(location)) return
        val p = route.progress(location, s.progress?.along ?: 0.0)
        var cue = s.cue
        if (p.stepIndex != lastCueStep) { lastCueStep = p.stepIndex; cuedAhead = false; cue++ }
        val next = p.toNext
        if (next != null && next < SkiRoute.CUE_DISTANCE && !cuedAhead) { cuedAhead = true; cue++ }
        var reroutes = s.reroutes
        val goal = s.goalKey
        if (p.offRoute > SkiRoute.OFF_ROUTE_LIMIT && goal != null && !rerouting) {
            reroutes++
            rerouting = true
            val started = startCount
            scope.launch {
                try {
                    val new = preview(goal, location, resort) ?: return@launch
                    // Inzwischen beendet oder ein anderes Ziel gewählt: Die neue Wahl gilt.
                    if (_state.value.route != null && startCount == started) start(new, goal, location)
                } finally { rerouting = false }
            }
        }
        _state.value = s.copy(progress = p, cue = cue, reroutes = reroutes)
    }
}
