package com.greg.skitracker.core.crew

import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.routing.SkiNetwork
import com.greg.skitracker.core.routing.SkiRoute
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Beispielfreund „Alex“, der in Ischgl über echte Pisten und Lifte fährt (wie `DemoFriend.swift`).
 * Die Runde wird mit dem [SkiNetwork] geplant und endlos wiederholt; die Position hängt nur von der Uhrzeit ab.
 */
class DemoFriend(network: SkiNetwork, resort: Resort, ability: SkiNetwork.Ability = SkiNetwork.Ability.INTERMEDIATE) {
    data class Position(val point: GeoPoint, val onLift: Boolean, val title: String, /** m/s */ val speed: Double)

    private val times = ArrayList<Double>()
    private val points = ArrayList<GeoPoint>()
    private val stepIndex = ArrayList<Int>()
    private var steps: List<SkiRoute.Step> = emptyList()

    /** Dauer einer Runde, s. */
    var cycle = 0.0
        private set

    /** Gefahrene Pisten der Runde (für die Crew-Karte). */
    val pisteKeys = ArrayList<String>()

    val isEmpty: Boolean get() = points.size < 2

    init {
        build(network, resort, ability)
    }

    private fun build(network: SkiNetwork, resort: Resort, ability: SkiNetwork.Ability) {
        val firstGoal = LOOP_GOALS.firstOrNull { !network.liftTops[it].isNullOrEmpty() } ?: return
        val startNode = network.liftTops[firstGoal]?.firstOrNull() ?: return
        var position = network.nodes[startNode].point
        val route = ArrayList<SkiRoute.Step>()
        for (goal in LOOP_GOALS.drop(1) + firstGoal) {
            val hops = network.route(position, network.goalNodes(goal), ability) ?: continue
            route += SkiRoute(hops, resort, goal).steps
            val top = network.liftTops[goal]?.firstOrNull()
            val lift = resort.liftForGroup(goal)
            if (network.liftBottoms[goal]?.firstOrNull() != null && top != null && lift != null) {
                val length = GeoMath.length(lift.line)
                route += SkiRoute.Step(0, SkiRoute.Step.Kind.Lift, goal, lift.title, length, lift.duration ?: (length / 5), SkiRoute.Turn.STRAIGHT, lift.line, 0.0)
                position = network.nodes[top].point
            }
        }
        steps = route
        var t = 0.0
        for ((i, step) in route.withIndex()) {
            val len = max(GeoMath.length(step.line), 1.0)
            var along = 0.0
            for ((k, p) in step.line.withIndex()) {
                if (k > 0) along += GeoMath.distance(step.line[k - 1], p)
                times += t + step.time * along / len
                points += p
                stepIndex += i
            }
            t += step.time
            val key = step.key
            if (step.kind is SkiRoute.Step.Kind.Piste && key != null && key !in pisteKeys) pisteKeys += key
        }
        cycle = t
    }

    /** Wo Alex zum Zeitpunkt [date] ist (Unix-Sekunden; gerechnet wie iOS ab 2001, gleiche Zeit = gleicher Ort). */
    fun position(date: Time): Position? {
        if (points.size < 2 || cycle <= 0) return null
        val t = ((date - 978_307_200.0) % cycle).let { if (it < 0) it + cycle else it }
        var lo = 0
        var hi = times.size - 1
        while (lo < hi - 1) {
            val mid = (lo + hi) / 2
            if (times[mid] <= t) lo = mid else hi = mid
        }
        val t0 = times[lo]
        val t1 = max(times[hi], t0 + 0.001)
        val f = min(max((t - t0) / (t1 - t0), 0.0), 1.0)
        val a = points[lo]
        val b = points[hi]
        val p = GeoPoint(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f)
        val step = steps[stepIndex[lo]]
        return Position(p, step.kind == SkiRoute.Step.Kind.Lift, step.title, GeoMath.distance(a, b) / (t1 - t0))
    }

    companion object {
        /** Stationen der Runde (Talstationen). Fehlt eine Station im Paket, wird sie übersprungen. */
        val LOOP_GOALS = listOf("lift:B3", "lift:B4", "lift:A3", "lift:B5", "lift:B2", "lift:B3")

        const val DEMO_ID = "A1E0A1E0-0000-4000-8000-00000000A1E0"

        /** Crew-Karte des Beispielfreunds: Werte so gewählt, dass er knapp vor dir liegt. */
        fun card(resort: Resort, collection: PisteCollection?, me: CrewCard, loopPistes: List<String>, now: Time): CrewCard {
            val all = collection?.items?.map { it.key } ?: emptyList()
            val target = min(all.size, max((all.size * 0.35).toInt(), me.pistes.size + 3))
            val keys = loopPistes.filter { it in all }.toMutableList()
            for (key in all) if (keys.size < target && key !in keys && abs(stableHash(key)) % 3 == 0L) keys += key
            for (key in all) if (keys.size < target && key !in keys) keys += key
            return CrewCard(
                id = DEMO_ID, name = "Alex", color = "#7A5CFF", updated = now, resortID = resort.id, isDemo = true,
                pisteTotal = all.size, pistes = keys, days = max(4, me.days + 1), runs = max(42, me.runs + 5),
                descent = max(18_400.0, me.descent * 0.9), distance = max(96_000.0, me.distance * 0.95),
                topSpeed = 77.1 / 3.6, longestAirtime = 1.2, maxLean = 48.0, maxG = 1.31,
            )
        }

        /** Stabiler Hash wie auf iOS (djb2 über UTF-8, 64 Bit mit Überlauf). */
        fun stableHash(s: String): Long {
            var h = 5381L
            for (b in s.toByteArray()) h = h * 33 + (b.toInt() and 0xFF)
            return h
        }
    }
}
