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
 * Fortschritt halten und bei mehr als [SkiRoute.OFF_ROUTE_LIMIT] Abstand neu planen. Komplett offline; während einer
 * Aufzeichnung auch in der Tasche, dann mit Ansagen. Heute geschlossene Lifte und Pisten werden gemieden, solange der
 * Stand frisch ist.
 */
class NavigationService(
    private val scope: CoroutineScope,
    initialAbility: SkiNetwork.Ability = SkiNetwork.Ability.INTERMEDIATE,
    /** Speichert das gewählte Können. */
    private val saveAbility: (SkiNetwork.Ability) -> Unit = {},
    initialSpeaks: Boolean = true,
    private val saveSpeaks: (Boolean) -> Unit = {},
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    /** Ob man gerade im Lift sitzt (aus der laufenden Aufzeichnung). */
    @Volatile var isOnLift: () -> Boolean = { false }
    /**
     * Selbst gewählter Start für die Planung; null = eigener Standort. Gilt bis zum Beenden der App, damit morgen
     * niemand versehentlich von der Hütte von gestern losgeschickt wird.
     */
    private val _origin = kotlinx.coroutines.flow.MutableStateFlow<NavigationOrigin?>(null)
    val origin: kotlinx.coroutines.flow.StateFlow<NavigationOrigin?> = _origin
    fun setOrigin(o: NavigationOrigin?) { _origin.value = o }

    /** Ziel einer Route: Piste (ihr Start), Lift (Talstation) oder ein fester Punkt. */
    sealed interface Goal {
        data class Group(val key: String) : Goal
        data class Point(val point: GeoPoint, val title: String) : Goal
        /** Runde über diese Pisten, in dieser Reihenfolge (iOS 4.24). */
        data class Tour(val keys: List<String>) : Goal
    }

    /** Ort, zu dem man fahren kann (Hütte, WC, Talstation). */
    data class Place(val point: GeoPoint, val title: String)

    data class State(
        val ability: SkiNetwork.Ability,
        val route: SkiRoute? = null,
        val goalKey: String? = null,
        val progress: SkiRoute.Progress? = null,
        /** Zählt hoch bei jedem neuen Schritt und kurz vor einer Abzweigung (für Vibration). */
        val cue: Int = 0,
        /** Zählt hoch bei jeder Neuplanung. */
        val reroutes: Int = 0,
        /** Ansagen sprechen. */
        val speaks: Boolean = true,
        /** Runde über neue Pisten statt eines Ziels. */
        val isTour: Boolean = false,
    ) {
        val isActive: Boolean get() = route != null
    }

    private val _state = MutableStateFlow(State(initialAbility, speaks = initialSpeaks))
    val state: StateFlow<State> = _state.asStateFlow()

    /** Heute geschlossen (`groupKey`), leer ohne frischen Stand. */
    var closedGroups: () -> Set<String> = { emptySet() }
    /** Spricht einen Satz (Text-to-Speech der App); stop = verstummen. */
    var speak: (String) -> Unit = {}
    var stopSpeaking: () -> Unit = {}

    @Volatile var network: SkiNetwork? = null
        private set
    private val _exits = MutableStateFlow<LiftExits?>(null)
    /** Pisten ab jeder Bergstation; da, sobald [prepare] fertig ist. */
    val exits: StateFlow<LiftExits?> = _exits.asStateFlow()
    private var resort: Resort? = null
    private var building: Deferred<Pair<SkiNetwork, LiftExits>>? = null
    private var lastCueStep = -1
    private var cuedAhead = false
    private var saidArrived = false
    @Volatile private var rerouting = false
    private var lastReroute = Double.NEGATIVE_INFINITY
    /** Fester Zielpunkt oder Runde statt Piste oder Lift (Freund, Treffpunkt, Hütte). */
    private var goalPoint: Goal? = null
    /** Zählt hoch, wenn jemand eine Route startet oder beendet. */
    @Volatile private var startCount = 0

    fun setAbility(a: SkiNetwork.Ability) {
        _state.value = _state.value.copy(ability = a)
        saveAbility(a)
    }

    fun setSpeaks(on: Boolean) {
        _state.value = _state.value.copy(speaks = on)
        saveSpeaks(on)
        if (!on) stopSpeaking()
    }

    /** Netz im Hintergrund aufbauen (einmal je Skigebiet). */
    suspend fun prepare(resort: Resort): SkiNetwork {
        network?.let { if (this.resort?.id == resort.id) return it }
        this.resort = resort
        val task = synchronized(this) { building ?: scope.async(Dispatchers.Default) { SkiNetwork(resort).let { it to LiftExits(resort, it) } }.also { building = it } }
        val (net, exits) = task.await()
        network = net
        _exits.value = exits
        building = null
        return net
    }

    /** Nur planen, ohne zu starten. */
    suspend fun preview(goal: Goal, start: GeoPoint, resort: Resort): SkiRoute? {
        val net = prepare(resort)
        val ability = _state.value.ability
        val closed = closedGroups()
        return withContext(Dispatchers.Default) {
            var tourCount = 0
            val hops = when (goal) {
                // Zum gewählten Ziel selbst darf man auch, wenn es zu ist.
                is Goal.Group -> net.route(start, net.goalNodes(goal.key), ability, closed - goal.key)
                is Goal.Point -> net.route(start, net.near(goal.point, POINT_GOAL_RADIUS), ability, closed)
                is Goal.Tour -> PisteTour.along(goal.keys, net, start, ability, closed)?.also { tourCount = it.keys.size }?.hops
            }
            val title = when (goal) {
                is Goal.Group -> resort.titleForGroup(goal.key)
                is Goal.Point -> goal.title
                is Goal.Tour -> tourTitle(tourCount)
            }
            hops?.let { SkiRoute(it, resort, title) }
        }
    }

    suspend fun preview(key: String, start: GeoPoint, resort: Resort): SkiRoute? = preview(Goal.Group(key), start, resort)

    /** Runde über Pisten, die noch fehlen: so viele wie möglich in dieser Zeit (reine Fahrzeit), nur offene und passend zum Können. */
    suspend fun planTour(wanted: Set<String>, start: GeoPoint, resort: Resort, maxTime: Double, maxCount: Int = 12, limits: PisteTour.Limits? = null): PisteTour? {
        val net = prepare(resort)
        val ability = _state.value.ability
        val closed = closedGroups()
        return withContext(Dispatchers.Default) { PisteTour.plan(net, start, wanted, ability, closed, maxTime, maxCount, limits) }
    }

    /** Schnellster Weg zu einem dieser Orte (nächste Hütte, nächstes WC). Luftlinie sagt am Berg wenig, deshalb wird
     *  zu jedem geplant. */
    suspend fun nearest(places: List<Place>, start: GeoPoint, resort: Resort): Pair<Goal, SkiRoute>? {
        var best: Pair<Goal, SkiRoute>? = null
        for (place in places) {
            val goal = Goal.Point(place.point, place.title)
            val route = preview(goal, start, resort) ?: continue
            if (route.time < (best?.second?.time ?: Double.POSITIVE_INFINITY)) best = goal to route
        }
        return best
    }

    /** Route planen und starten. false, wenn es keinen Weg gibt. */
    suspend fun navigate(goal: Goal, start: GeoPoint, resort: Resort): Boolean {
        val route = preview(goal, start, resort) ?: return false
        start(route, goal, start)
        return true
    }

    suspend fun navigate(key: String, start: GeoPoint, resort: Resort): Boolean = navigate(Goal.Group(key), start, resort)

    fun start(route: SkiRoute, goalKey: String, location: GeoPoint?) = start(route, Goal.Group(goalKey), location)

    fun start(route: SkiRoute, goal: Goal, location: GeoPoint?) {
        startCount++
        set(route, goal, location)
        say(NavigationVoice.Moment.Start, route.steps.firstOrNull())
    }

    private fun set(route: SkiRoute, goal: Goal, location: GeoPoint?) {
        lastCueStep = 0
        cuedAhead = false
        saidArrived = false
        val s = _state.value
        val key = (goal as? Goal.Group)?.key
        goalPoint = goal.takeIf { it !is Goal.Group }
        _state.value = s.copy(route = route, goalKey = key, progress = location?.let { route.progress(it) }, cue = s.cue + 1, isTour = goal is Goal.Tour)
    }

    fun stop() {
        startCount++
        goalPoint = null
        stopSpeaking()
        _state.value = _state.value.copy(route = null, goalKey = null, progress = null, isTour = false)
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
        if (p.arrived) {
            if (!saidArrived) { saidArrived = true; cue++; say(NavigationVoice.Moment.Arrived, null) }
            _state.value = s.copy(progress = p, cue = cue)
            return
        }
        val next = p.toNext
        if (p.stepIndex != lastCueStep) {
            lastCueStep = p.stepIndex; cuedAhead = false; cue++
            say(NavigationVoice.Moment.Now, route.steps.getOrNull(p.stepIndex))
        } else if (next != null && next < SkiRoute.CUE_DISTANCE && !cuedAhead) {
            cuedAhead = true; cue++
            say(NavigationVoice.Moment.Ahead(next), route.steps.getOrNull(p.stepIndex + 1))
        }
        _state.value = s.copy(progress = p, cue = cue)
        var goal: Goal = goalPoint ?: s.goalKey?.let { Goal.Group(it) } ?: return
        // Im Lift kann man nicht abbiegen, und unter ihm liegen fremde Pisten (iOS 4.23)
        if (p.offRoute > SkiRoute.OFF_ROUTE_LIMIT && !isOnLift() && !rerouting && now() - lastReroute >= REROUTE_INTERVAL) {
            val current = goal
            if (current is Goal.Tour) {
                // Schon gefahrene Pisten der Runde nicht noch einmal ansteuern
                val left = route.remaining(current.keys, p.along)
                if (left.isEmpty()) return
                goal = Goal.Tour(left)
            }
            rerouting = true
            lastReroute = now()
            val started = startCount
            scope.launch {
                try {
                    val new = preview(goal, location, resort) ?: return@launch
                    // Inzwischen beendet oder ein anderes Ziel gewählt: Die neue Wahl gilt.
                    if (_state.value.route == null || startCount != started || new == _state.value.route) return@launch
                    set(new, goal, location)
                    _state.value = _state.value.copy(reroutes = _state.value.reroutes + 1)
                    say(NavigationVoice.Moment.Reroute, null)
                } finally { rerouting = false }
            }
        }
    }

    /** Etwas anderes als eine Anweisung sagen (Ansage im Lift). Eine Anweisung danach hat Vorrang und bricht es ab. */
    fun announce(text: String) = speak(text)

    private fun say(moment: NavigationVoice.Moment, step: SkiRoute.Step?) {
        if (!_state.value.speaks) return
        val text = NavigationVoice.text(moment, step, _state.value.route?.goalTitle ?: "")
        if (text.isNotEmpty()) speak(text)
    }

    companion object {
        /** Umkreis, in dem ein Punkt neben der Piste noch als Ziel erreichbar ist, m. */
        const val POINT_GOAL_RADIUS = 150.0
        fun tourTitle(count: Int) = if (count == 1) "1 neue Piste" else "$count neue Pisten"

        /** Höchstens so oft neu planen, s. */
        const val REROUTE_INTERVAL = 8.0
    }
}

/** Was die Navigation sagt: kurz und mit dem, was man auf der Piste braucht (wie `NavigationVoice.swift`). */
object NavigationVoice {
    sealed interface Moment {
        data object Start : Moment
        data class Ahead(val meters: Double) : Moment
        data object Now : Moment
        data object Reroute : Moment
        data object Arrived : Moment
    }

    fun text(moment: Moment, step: SkiRoute.Step?, goal: String): String = when (moment) {
        Moment.Arrived -> "Du bist da: ${spoken(goal)}."
        Moment.Reroute -> "Neue Route."
        Moment.Start -> if (step == null) "Los geht's nach ${spoken(goal)}." else "Los geht's nach ${spoken(goal)}. ${action(step)}."
        is Moment.Ahead -> if (step == null) "" else "In ${maxOf(10, (Math.round(moment.meters / 10) * 10).toInt())} Metern: ${action(step)}."
        Moment.Now -> if (step == null) "" else action(step) + "."
    }

    fun action(step: SkiRoute.Step): String {
        val name = spoken(step.title)
        return when (step.kind) {
            SkiRoute.Step.Kind.Lift -> "Nimm den Lift $name"
            SkiRoute.Step.Kind.Walk -> "Ein Stück schieben"
            is SkiRoute.Step.Kind.Piste -> when (step.turn) {
                SkiRoute.Turn.LEFT -> "Links auf $name"
                SkiRoute.Turn.RIGHT -> "Rechts auf $name"
                SkiRoute.Turn.STRAIGHT -> "Geradeaus auf $name"
            }
        }
    }

    private val piste = Regex("(?:Piste )?(\\d{1,3})([a-z]?)(?: (.+))?")
    private val lift = Regex("[A-Z]\\d{1,2} (.+)")

    /** „14a Idjochabfahrt“ → „Piste 14 a, Idjochabfahrt“, damit die Stimme Nummern richtig liest. */
    fun spoken(title: String): String {
        piste.matchEntire(title)?.let { m ->
            var out = "Piste ${m.groupValues[1]}"
            if (m.groupValues[2].isNotEmpty()) out += " ${m.groupValues[2]}"
            if (m.groupValues[3].isNotEmpty()) out += ", ${m.groupValues[3]}"
            return out
        }
        // Lift „B3 Idjochbahn“: Der Name reicht, die Nummer steht am Lift.
        lift.matchEntire(title)?.let { return it.groupValues[1] }
        return title
    }
}
