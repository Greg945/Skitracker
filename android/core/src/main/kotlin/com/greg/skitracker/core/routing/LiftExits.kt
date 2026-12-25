package com.greg.skitracker.core.routing

import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import java.util.PriorityQueue

/** Welche Pisten an der Bergstation eines Lifts losgehen, auch über einen kurzen Skiweg oder das erste Stück einer anderen Piste (wie `LiftExits.swift`). */
class LiftExits(resort: Resort, net: SkiNetwork, tuning: Tuning = Tuning()) {
    data class Exit(
        /** `Piste.groupKey` */
        val key: String,
        val ref: String,
        val difficulty: PisteDifficulty,
        /** Weg von der Bergstation bis zum Einstieg, m. */
        val distance: Double,
    )

    data class Tuning(
        /** Pisten rund um die Bergstation, m. */
        val stationRadius: Double = 120.0,
        /** Pisten, die höher beginnen, erreicht man nur zu Fuß, m. */
        val maxClimb: Double = 5.0,
        /** So weit fährt man höchstens bis zur Abzweigung, m. */
        val maxDistance: Double = 350.0,
        /** So viel der Piste muss ab dort noch vor einem liegen, m. Sonst endet sie nur an der Station. */
        val minRemaining: Double = 250.0,
    )

    /** Je Lift (`groupKey`), die nächsten zuerst. */
    private val exits: Map<String, List<Exit>>

    init {
        val numbered = PisteCollection.numberedPistes(resort)
        val remaining = mutableMapOf<String, Map<Int, Double>>()
        exits = net.liftTops.mapValues { (_, tops) ->
            // Bei zwei Sektionen zählt die oberste Station.
            val top = tops.maxBy { net.nodes[it].elevation ?: 0.0 }
            val found = mutableMapOf<String, Double>()
            for ((node, distance) in net.distances(top, tuning.stationRadius, tuning.maxClimb, tuning.maxDistance)) {
                for (e in net.edges[node]) {
                    val piste = (e.kind as? SkiNetwork.EdgeKind.Piste)?.key ?: continue
                    if (piste !in numbered || distance >= (found[piste] ?: Double.POSITIVE_INFINITY)) continue
                    if ((remaining.getOrPut(piste) { net.remainingLengths(piste) }[node] ?: 0.0) >= tuning.minRemaining) found[piste] = distance
                }
            }
            found.map { (piste, distance) -> numbered.getValue(piste).let { Exit(piste, it.ref ?: "", it.difficulty, distance) } }
                .sortedWith(compareBy({ it.distance }, { it.ref }))
        }
    }

    fun ofLift(key: String): List<Exit> = exits[key].orEmpty()

    /** Lifte (`groupKey`), von deren Bergstation man auf diese Piste kommt, die nächsten zuerst. */
    fun liftsTo(pisteKey: String): List<String> = exits
        .mapNotNull { (lift, list) -> list.firstOrNull { it.key == pisteKey }?.let { lift to it.distance } }
        .sortedWith(compareBy({ it.second }, { it.first })).map { it.first }
}

/** Strecke ab einer Station zu allen Knoten bis [limit], nur über Pisten und Übergänge, ohne Lift. */
fun SkiNetwork.distances(station: Int, radius: Double, maxClimb: Double, limit: Double): Map<Int, Double> {
    val from = nodes[station]
    val best = mutableMapOf<Int, Double>()
    val open = PriorityQueue<Pair<Int, Double>>(compareBy { it.second })
    fun offer(node: Int, d: Double) {
        if (d < (best[node] ?: Double.POSITIVE_INFINITY)) { best[node] = d; open += node to d }
    }
    for (j in near(from.point, radius)) {
        val a = from.elevation
        val b = nodes[j].elevation
        if (a == null || b == null || b <= a + maxClimb) offer(j, GeoMath.distance(from.point, nodes[j].point))
    }
    while (true) {
        val (node, d) = open.poll() ?: break
        if (d > best.getValue(node)) continue
        for (e in edges[node]) if (e.kind !is SkiNetwork.EdgeKind.Lift && d + e.distance <= limit) offer(e.to, d + e.distance)
    }
    return best
}

/** Wie weit es auf dieser Piste von jedem ihrer Knoten noch bergab geht, m (über alle anschließenden Wege). */
fun SkiNetwork.remainingLengths(key: String): Map<Int, Double> {
    val out = mutableMapOf<Int, Double>()
    val visiting = mutableSetOf<Int>()
    fun isOn(node: Int) = edges[node].any { (it.kind as? SkiNetwork.EdgeKind.Piste)?.key == key }
    fun length(node: Int): Double {
        out[node]?.let { return it }
        if (!visiting.add(node)) return 0.0
        var best = 0.0
        for (e in edges[node]) {
            val kind = e.kind
            if (kind is SkiNetwork.EdgeKind.Piste && kind.key == key) best = maxOf(best, e.distance + length(e.to))
            // Ende eines Wegs, der nächste schließt an
            else if (kind is SkiNetwork.EdgeKind.Walk && !isOn(node) && isOn(e.to)) best = maxOf(best, length(e.to))
        }
        visiting.remove(node)
        out[node] = best
        return best
    }
    for (node in nodes.indices) if (isOn(node)) length(node)
    return out
}
