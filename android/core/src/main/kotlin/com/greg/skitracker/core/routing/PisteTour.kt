package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.PisteDifficulty

/**
 * Eine Runde über mehrere Pisten (wie `PisteTour.swift`, iOS 4.24): immer als Nächstes die, die mit Hinweg und Abfahrt am
 * schnellsten gefahren ist. Nicht die beste aller Runden, aber eine gute, und in Millisekunden gerechnet.
 */
class PisteTour private constructor() {
    /** Pisten in der Reihenfolge, in der sie gefahren werden (`groupKey`). */
    val keys = ArrayList<String>()
    val hops = ArrayList<SkiNetwork.Hop>()
    val time: Double get() = hops.sumOf { it.time }

    /** Fahrzeit bis zum Anfang der ersten neuen Piste, s. */
    val timeToFirst: Double get() = hops.takeWhile { it.pisteKey == null || it.pisteKey != keys.firstOrNull() }.sumOf { it.time }

    /** Betriebsschluss: Nach jeder Piste der Runde muss man noch nach Hause kommen (iOS 4.26). */
    data class Limits(
        /** Beginn der Runde, Sekunden ab Mitternacht (Ortszeit). */
        val start: Double,
        /** Betriebsschluss je Lift, Minuten ab Mitternacht. */
        val closing: Map<String, Int>,
        val home: WayHome,
        /** Reserve auf die reine Fahrzeit (Anstehen, Pausen), wie beim Heimweg. */
        val timeFactor: Double = 1.3,
    ) {
        /** Ob man nach [elapsed] Sekunden Fahrzeit an diesem Knoten noch heimkommt. */
        fun allowsEnd(node: Int, elapsed: Double): Boolean = start + elapsed * timeFactor <= home.latestDeparture(node)

        /** Ob alle Lifte auf diesem Weg noch fahren, wenn man dort ankommt. */
        fun allows(way: List<SkiNetwork.Hop>, elapsed: Double): Boolean {
            var time = elapsed
            for (hop in way) {
                val k = hop.kind
                if (k is SkiNetwork.EdgeKind.Lift) { val close = closing[k.key]; if (close != null && start + time * timeFactor > close * 60.0) return false }
                time += hop.time
            }
            return true
        }
    }

    /** Abfahrt über eine ganze Piste. */
    private class Ride(val key: String, val difficulty: PisteDifficulty, val top: Int, val bottom: Int, val hops: List<SkiNetwork.Hop>, val time: Double, val distance: Double)

    private fun append(ride: Ride, open: MutableSet<String>) {
        hops += ride.hops
        keys += ride.key
        open -= ride.key
    }

    /** Hinweg. Liegt eine der gesuchten Pisten zum größten Teil darauf, ist sie damit erledigt. */
    private fun append(way: List<SkiNetwork.Hop>, rides: Map<String, Ride>, open: MutableSet<String>) {
        hops += way
        val passed = LinkedHashMap<String, Double>()
        for (hop in way) {
            val key = hop.pisteKey ?: continue
            if (key !in open) continue
            passed[key] = (passed[key] ?: 0.0) + hop.distance
        }
        for ((key, distance) in passed) if (distance >= PASSED_SHARE * (rides[key]?.distance ?: Double.POSITIVE_INFINITY)) {
            keys += key
            open -= key
        }
    }

    companion object {
        /** So viel einer Piste muss auf dem Weg liegen, damit sie als mitgenommen gilt. */
        const val PASSED_SHARE = 0.6

        /** Runde über höchstens [maxCount] der Pisten [wanted] in höchstens [maxTime] Sekunden reiner Fahrzeit. */
        fun plan(
            net: SkiNetwork, start: GeoPoint, wanted: Set<String>, ability: SkiNetwork.Ability, avoiding: Set<String> = emptySet(),
            maxTime: Double, maxCount: Int = 12, limits: Limits? = null,
        ): PisteTour? {
            val rides = rides(wanted - avoiding, net, ability)
            val open = rides.keys.toMutableSet()
            val tour = PisteTour()
            var from = net.starts(start)
            while (tour.keys.size < maxCount && open.isNotEmpty()) {
                val search = net.search(from, ability = ability, avoiding = avoiding)
                val left = maxTime - tour.time
                var bestKey: String? = null
                var bestTime = Double.POSITIVE_INFINITY
                for (key in open.sorted()) {
                    val ride = rides[key] ?: continue
                    if (!ability.allows(ride.difficulty)) continue
                    val time = search.cost(ride.top) + ride.time
                    if (time > left || time >= bestTime) continue
                    if (limits != null && (!limits.allowsEnd(ride.bottom, tour.time + time) || !limits.allows(search.hops(ride.top, net), tour.time))) continue
                    bestKey = key; bestTime = time
                }
                val ride = bestKey?.let { rides[it] } ?: break
                open -= ride.key   // vor dem Hinweg, sonst zählt sie doppelt
                tour.append(search.hops(ride.top, net), rides, open)
                tour.append(ride, open)
                from = listOf(ride.bottom to 0.0)
            }
            return if (tour.keys.isEmpty()) null else tour
        }

        /** Dieselben Pisten in fester Reihenfolge ab hier (Neuplanung unterwegs). Nicht erreichbare fallen weg. */
        fun along(keys: List<String>, net: SkiNetwork, start: GeoPoint, ability: SkiNetwork.Ability, avoiding: Set<String> = emptySet()): PisteTour? {
            val rides = rides(keys.toSet() - avoiding, net, ability)
            val open = rides.keys.toMutableSet()
            val tour = PisteTour()
            var from = net.starts(start)
            for (key in keys) {
                if (key !in open) continue
                val ride = rides[key] ?: continue
                if (!ability.allows(ride.difficulty)) continue
                val search = net.search(from, ability = ability, avoiding = avoiding)
                if (!search.cost(ride.top).isFinite()) continue
                tour.append(search.hops(ride.top, net), emptyMap(), open)
                tour.append(ride, open)
                from = listOf(ride.bottom to 0.0)
            }
            return if (tour.keys.isEmpty()) null else tour
        }

        private fun rides(keys: Set<String>, net: SkiNetwork, ability: SkiNetwork.Ability): Map<String, Ride> {
            val out = HashMap<String, Ride>()
            for (key in keys) {
                // Eine Piste besteht oft aus mehreren Wegen, manchmal mit verschiedener Schwierigkeit (nur die passenden zählen, wie iOS 4.80).
                // Gefahren wird ab dem Anfang, der am weitesten führt.
                for (top in net.pisteTops[key] ?: emptyList<Int>()) {
                    val ride = ride(key, top, net, ability) ?: continue
                    if (ride.distance > (out[key]?.distance ?: 0.0)) out[key] = ride
                }
            }
            return out
        }

        private fun ride(key: String, top: Int, net: SkiNetwork, ability: SkiNetwork.Ability): Ride? {
            val search = net.search(listOf(top to 0.0), along = key, ability = ability)
            val bottom = search.farthest ?: return null
            val hops = search.hops(bottom, net)
            val own = hops.filter { it.pisteKey == key }
            val difficulty = (own.firstOrNull()?.kind as? SkiNetwork.EdgeKind.Piste)?.difficulty ?: return null
            return Ride(key, difficulty, top, bottom, hops, hops.sumOf { it.time }, own.sumOf { it.distance })
        }
    }
}

val SkiNetwork.Hop.pisteKey: String? get() = (kind as? SkiNetwork.EdgeKind.Piste)?.key

/** Welche dieser Pisten noch vor einem liegen. Wer die halbe Piste gefahren ist, muss nicht noch einmal hinauf. */
fun SkiRoute.remaining(keys: List<String>, along: Double): List<String> = keys.filter { key ->
    val step = steps.lastOrNull { it.key == key } ?: return@filter false
    along < step.offset + step.distance / 2
}
