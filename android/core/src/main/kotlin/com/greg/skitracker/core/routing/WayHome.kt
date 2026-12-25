package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import java.util.PriorityQueue

/**
 * Bis wann man spätestens losmuss, damit man mit den letzten Liften noch ins Tal kommt (wie `WayHome.swift`).
 *
 * Rückwärts durchs Netz: Von jeder Stelle die späteste Abfahrtszeit, mit der das Tal noch erreichbar ist.
 * Ein Lift lässt einen nur bis zu seinem Betriebsschluss einsteigen; Gondeln und Pendelbahnen fahren auch
 * hinunter. Mit Reserve fürs Anstehen, weil ein verpasster letzter Lift eine lange Taxifahrt heißt.
 *
 * [closing]: Betriebsschluss je `Lift.groupKey` in Minuten ab Mitternacht (0 = heute zu).
 */
class WayHome(
    private val network: SkiNetwork,
    resort: Resort,
    val base: Base,
    closing: Map<String, Int>,
    closedPistes: Set<String> = emptySet(),
    ability: SkiNetwork.Ability,
    private val tuning: Tuning = Tuning(),
) {
    /** Wo man am Abend hinmuss. */
    enum class Base(val raw: String, val title: String, /** Talstationen im Ort. */ val liftKeys: List<String>) {
        ISCHGL("ischgl", "Ischgl", listOf("lift:A1", "lift:A2", "lift:A3")),
        SAMNAUN("samnaun", "Samnaun", listOf("lift:L1", "lift:L2"));

        companion object {
            fun fromRaw(s: String?): Base? = entries.firstOrNull { it.raw == s }
        }
    }

    data class Tuning(
        /** Reserve je Lift (Anstehen, letzter Wagen), s. */
        val liftBuffer: Double = 10 * 60.0,
        /** Allgemeine Reserve auf die Fahrzeit (Pausen, Stürze, Suchen). */
        val timeFactor: Double = 1.3,
        /** Danach werden die Pisten präpariert, Minuten ab Mitternacht. */
        val pistesClose: Int = 17 * 60,
        /** Standort muss so nah am Netz sein, m. */
        val startRadius: Double = 300.0,
    )

    data class Answer(
        /** Späteste Abfahrt, Sekunden ab Mitternacht (Ortszeit). */
        val latest: Double,
        /** Der Lift, der zuerst knapp wird; null = es geht ohne Lift ins Tal. */
        val criticalLift: String?,
    )

    /** Späteste Abfahrt je Knoten (s ab Mitternacht), −∞ = kein Weg. */
    private val latest = DoubleArray(network.nodes.size) { Double.NEGATIVE_INFINITY }
    private val critical = arrayOfNulls<String>(network.nodes.size)

    init {
        // Kanten umdrehen: (von, Fahrzeit, Lift)
        data class Reverse(val from: Int, val time: Double, val lift: String? = null)
        val incoming = List(network.nodes.size) { ArrayList<Reverse>() }
        for ((from, edges) in network.edges.withIndex()) {
            for (e in edges) {
                when (val k = e.kind) {
                    is SkiNetwork.EdgeKind.Piste -> {
                        if (!ability.allows(k.difficulty) || k.key in closedPistes) continue
                        incoming[e.to] += Reverse(from, e.time * tuning.timeFactor)
                    }
                    SkiNetwork.EdgeKind.Walk -> incoming[e.to] += Reverse(from, e.time * tuning.timeFactor)
                    is SkiNetwork.EdgeKind.Lift -> {
                        incoming[e.to] += Reverse(from, e.time, k.key)
                        if (runsDown(k.key, resort)) incoming[from] += Reverse(e.to, e.time, k.key)
                    }
                }
            }
        }
        val heap = PriorityQueue<Pair<Double, Int>>(compareByDescending { it.first })
        val end = tuning.pistesClose * 60.0
        for (node in base.liftKeys.flatMap { network.liftBottoms[it] ?: emptyList() }) {
            if (!isValley(node)) continue
            latest[node] = end
            heap += end to node
        }
        while (heap.isNotEmpty()) {
            val (time, node) = heap.poll()
            if (time < latest[node]) continue
            for (r in incoming[node]) {
                var departure = time - r.time
                var limit = critical[node]
                if (r.lift != null) {
                    // Ohne bekannte Zeiten nicht darauf verlassen.
                    val close = closing[r.lift]?.takeIf { it > 0 } ?: continue
                    val last = close * 60.0
                    if (last < departure) { departure = last; limit = r.lift }
                    departure -= tuning.liftBuffer
                    if (limit == null) limit = r.lift
                }
                if (departure > latest[r.from]) {
                    latest[r.from] = departure
                    critical[r.from] = limit
                    heap += departure to r.from
                }
            }
        }
    }

    /** Nur die Station im Ort zählt, nicht die Mittelstation (gleiche Liftnummer). */
    private fun isValley(node: Int): Boolean {
        val all = base.liftKeys.flatMap { network.liftBottoms[it] ?: emptyList() }.mapNotNull { network.nodes[it].elevation }
        val lowest = all.minOrNull() ?: return true
        val own = network.nodes[node].elevation ?: return true
        return own < lowest + 150
    }

    /** Späteste Abfahrt von hier. null: nicht im Netz ([isOnNetwork]) oder kein Weg (mehr). */
    /** Späteste Abfahrt an einem Knoten des Netzes (s ab Mitternacht), −∞ = kein Weg. */
    fun latestDeparture(node: Int): Double = latest[node]

    fun latestDeparture(p: GeoPoint): Answer? {
        var best: Answer? = null
        for (i in network.near(p, tuning.startRadius)) {
            if (!latest[i].isFinite()) continue
            val t = latest[i] - GeoMath.distance(p, network.nodes[i].point) / network.tuning.walkSpeed * 0.5
            if (t > (best?.latest ?: Double.NEGATIVE_INFINITY)) best = Answer(t, critical[i])
        }
        return best
    }

    /** Ob hier überhaupt Pisten oder Stationen sind. Mitten auf einer Liftfahrt oder im Gelände nicht; dann lässt sich
     *  nichts sagen, auch nicht „kein Weg mehr“. */
    fun isOnNetwork(p: GeoPoint): Boolean = network.near(p, tuning.startRadius).isNotEmpty()

    companion object {
        private fun runsDown(key: String, resort: Resort): Boolean {
            val kind = resort.liftForGroup(key)?.kind ?: return false
            return kind == LiftKind.GONDOLA || kind == LiftKind.CABLE_CAR
        }

        /** Talstationen im Ort (je Lift die unterste). */
        fun valleyStations(base: Base, resort: Resort): List<GeoPoint> = base.liftKeys.mapNotNull { key ->
            resort.lifts.filter { it.groupKey == key }.minByOrNull { it.bottomElevation ?: Double.POSITIVE_INFINITY }?.line?.firstOrNull()
        }
    }
}
