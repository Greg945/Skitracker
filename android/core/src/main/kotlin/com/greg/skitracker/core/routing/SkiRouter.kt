package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.LocalProjection
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Navigation im Skigebiet (wie `SkiRouter.swift`): Pisten und Lifte als gerichteter Graph, kürzeste Fahrzeit per
 * Dijkstra. Pisten nur bergab (Richtung aus den Höhen im Paket), Lifte nur von der Tal- zur Bergstation.
 * Zwischen nahen Pisten und an Lift-Stationen gibt es kurze Übergänge. Wartezeiten zählen bewusst nicht.
 */
class SkiNetwork(resort: Resort, val tuning: Tuning = Tuning()) {
    /** Welche Pisten erlaubt sind. */
    @Serializable
    enum class Ability {
        /** nur blaue (und Skiwege) */
        @SerialName("easy") EASY,

        /** blaue und rote */
        @SerialName("intermediate") INTERMEDIATE,

        /** alle */
        @SerialName("expert") EXPERT;

        fun allows(d: PisteDifficulty): Boolean = when (d) {
            PisteDifficulty.NOVICE, PisteDifficulty.EASY, PisteDifficulty.UNKNOWN -> true
            PisteDifficulty.INTERMEDIATE -> this != EASY
            PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT, PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> this == EXPERT
        }
    }

    sealed class EdgeKind {
        data class Piste(val key: String, val difficulty: PisteDifficulty) : EdgeKind()
        data class Lift(val key: String) : EdgeKind()
        data object Walk : EdgeKind()
    }

    data class Node(val point: GeoPoint, val elevation: Double?)
    data class Edge(val to: Int, val kind: EdgeKind, val distance: Double, /** Fahrzeit in s. */ val time: Double)

    data class Tuning(
        /** Abstand der Stützpunkte entlang einer Piste, m. */
        val step: Double = 20.0,
        /** Übergang zwischen zwei Pisten bis zu diesem Abstand, m. */
        val linkRadius: Double = 25.0,
        /** Übergang Piste ↔ Lift-Station, m. */
        val stationRadius: Double = 60.0,
        /** Übergänge dürfen höchstens so viel bergauf gehen, m. */
        val maxClimb: Double = 3.0,
        /** Tempo auf der Piste, m/s. */
        val runSpeed: Double = 25 / 3.6,
        /** Gehen/Schieben, m/s. */
        val walkSpeed: Double = 1.2,
        /** Fester Aufschlag je Übergang (Abschnallen, Orientieren), s. */
        val transferPenalty: Double = 20.0,
        /** Liftfahrt ohne Plan-Fahrzeit, m/s. */
        val liftSpeed: Double = 5.0,
        /** Einstieg ins Netz vom eigenen Standort, m. */
        val startRadius: Double = 200.0,
    )

    val nodes = ArrayList<Node>()
    val edges = ArrayList<MutableList<Edge>>()
    private val grid = HashMap<Long, MutableList<Int>>()

    /** Knoten der Tal- bzw. Bergstation je Lift-Gruppe. */
    val liftBottoms = HashMap<String, MutableList<Int>>()
    val liftTops = LinkedHashMap<String, MutableList<Int>>()

    /** Oberster Knoten je Pisten-Gruppe (Start der Piste). */
    val pisteTops = HashMap<String, MutableList<Int>>()
    private val projection: LocalProjection

    init {
        val c = resort.manifest.center
        projection = LocalProjection(GeoPoint(latitude = if (c.size > 1) c[1] else 47.0, longitude = c.firstOrNull() ?: 10.0))

        val pisteNodes = ArrayList<Int>()
        for (piste in resort.pistes) {
            if (piste.isArea || piste.line.size < 2) continue
            var line = piste.line
            var ele = piste.elevations
            if (ele != null && ele.size == line.size && ele.first() < ele.last()) {
                line = line.reversed(); ele = ele.reversed()
            }
            var prev: Int? = null
            for ((p, e) in densify(line, ele, tuning.step)) {
                val idx = addNode(Node(p, e))
                pisteNodes += idx
                if (prev != null) {
                    val d = GeoMath.distance(nodes[prev].point, p)
                    edges[prev] += Edge(idx, EdgeKind.Piste(piste.groupKey, piste.difficulty), d, d / tuning.runSpeed)
                } else if (!piste.isConnection) {
                    pisteTops.getOrPut(piste.groupKey) { ArrayList() } += idx
                }
                prev = idx
            }
        }
        // Übergänge zwischen Pisten
        for (idx in pisteNodes) {
            val n = nodes[idx]
            for (j in near(n.point, tuning.linkRadius)) {
                if (j == idx || edges[idx].any { it.to == j }) continue
                val a = n.elevation
                val b = nodes[j].elevation
                if (a != null && b != null && b > a + tuning.maxClimb) continue
                val d = GeoMath.distance(n.point, nodes[j].point)
                edges[idx] += Edge(j, EdgeKind.Walk, d, d / tuning.walkSpeed + 2)
            }
        }
        // Lifte: Tal → Berg, Stationen mit nahen Pistenknoten verbinden
        for (lift in resort.lifts) {
            if (lift.line.size < 2) continue
            val bottom = addNode(Node(lift.line[0], lift.bottomElevation))
            val top = addNode(Node(lift.line.last(), lift.topElevation))
            val length = if (lift.length > 0) lift.length else GeoMath.length(lift.line)
            edges[bottom] += Edge(top, EdgeKind.Lift(lift.groupKey), length, lift.duration ?: (length / tuning.liftSpeed))
            liftBottoms.getOrPut(lift.groupKey) { ArrayList() } += bottom
            liftTops.getOrPut(lift.groupKey) { ArrayList() } += top
            for (j in near(lift.line[0], tuning.stationRadius)) {
                if (j == bottom || j == top) continue
                val d = GeoMath.distance(nodes[j].point, lift.line[0])
                edges[j] += Edge(bottom, EdgeKind.Walk, d, d / tuning.walkSpeed + tuning.transferPenalty)
            }
            for (j in near(lift.line.last(), tuning.stationRadius)) {
                if (j == bottom || j == top) continue
                val d = GeoMath.distance(nodes[j].point, lift.line.last())
                edges[top] += Edge(j, EdgeKind.Walk, d, d / tuning.walkSpeed + tuning.transferPenalty)
            }
        }
        // Sektionen einer Bahn und Umstiege zwischen Liften an derselben Station
        val allBottoms = liftBottoms.values.flatten().toHashSet()
        for ((_, tops) in liftTops) for (t in tops) {
            for (j in near(nodes[t].point, tuning.stationRadius)) {
                if (j == t || j !in allBottoms) continue
                val d = GeoMath.distance(nodes[t].point, nodes[j].point)
                edges[t] += Edge(j, EdgeKind.Walk, d, d / tuning.walkSpeed + tuning.transferPenalty)
            }
        }
    }

    // Aufbau

    private fun addNode(n: Node): Int {
        nodes += n
        edges.add(ArrayList())
        val idx = nodes.size - 1
        grid.getOrPut(cell(n.point)) { ArrayList() } += idx
        return idx
    }

    private fun key(x: Int, y: Int): Long = (x.toLong() shl 32) or (y.toLong() and 0xffffffffL)

    private fun cellXY(p: GeoPoint): Pair<Int, Int> {
        val q = projection.project(p)
        return floor(q.east / 50).toInt() to floor(q.north / 50).toInt()
    }

    private fun cell(p: GeoPoint): Long = cellXY(p).let { key(it.first, it.second) }

    /** Knoten im Umkreis (m). */
    fun near(p: GeoPoint, radius: Double): List<Int> {
        val (cx, cy) = cellXY(p)
        val r = ceil(radius / 50).toInt()
        val out = ArrayList<Int>()
        for (dx in -r..r) for (dy in -r..r) {
            for (j in grid[key(cx + dx, cy + dy)] ?: continue) if (GeoMath.distance(p, nodes[j].point) <= radius) out += j
        }
        return out
    }

    // Ziele

    /** Zielknoten für eine Piste (ihr oberster Punkt) oder einen Lift (Talstation). */
    fun goalNodes(groupKey: String): List<Int> =
        if (groupKey.startsWith("lift:")) liftBottoms[groupKey] ?: emptyList() else pisteTops[groupKey] ?: emptyList()

    // Suche

    data class Hop(val from: GeoPoint, val to: GeoPoint, val kind: EdgeKind, val distance: Double, val time: Double)

    /** Einstieg ins Netz: Knoten um den Standort mit der Zeit dorthin. */
    fun starts(p: GeoPoint): List<Pair<Int, Double>> =
        near(p, tuning.startRadius).map { it to GeoMath.distance(p, nodes[it].point) / tuning.walkSpeed * 0.5 }

    /** Fahrzeiten ab einem Start zu allen Knoten (Dijkstra), wie `SkiNetwork.Search` (iOS 4.24). */
    class Search internal constructor(private val best: DoubleArray, private val prev: IntArray, private val prevEdge: Array<Edge?>) {
        var reached: Int? = null; internal set
        /** Knoten mit der längsten Fahrzeit. */
        var farthest: Int? = null; internal set

        fun cost(node: Int): Double = best[node]

        /** Weg zum Knoten, leer am Start selbst. */
        fun hops(goal: Int, net: SkiNetwork): List<Hop> {
            val hops = ArrayList<Hop>()
            var node = goal
            while (prev[node] >= 0) {
                val e = prevEdge[node] ?: break
                hops += Hop(net.nodes[prev[node]].point, net.nodes[node].point, e.kind, e.distance, e.time)
                node = prev[node]
            }
            return hops.reversed()
        }
    }

    /** [goals]: Suche endet beim ersten erreichten; leer = überallhin. */
    fun search(starts: List<Pair<Int, Double>>, goals: Set<Int> = emptySet(), ability: Ability, avoiding: Set<String> = emptySet()): Search =
        search(starts, goals) { e ->
            when (val k = e.kind) {
                is EdgeKind.Piste -> ability.allows(k.difficulty) && k.key !in avoiding
                is EdgeKind.Lift -> k.key !in avoiding
                EdgeKind.Walk -> true
            }
        }

    /** Nur auf dieser Piste, mit Übergängen zwischen ihren Teilstücken. */
    fun search(starts: List<Pair<Int, Double>>, along: String, ability: Ability? = null): Search {
        fun isOn(node: Int) = edges[node].any { (it.kind as? EdgeKind.Piste)?.key == along }
        return search(starts, emptySet()) { e ->
            when (val k = e.kind) {
                is EdgeKind.Piste -> k.key == along && (ability == null || ability.allows(k.difficulty))
                is EdgeKind.Lift -> false
                EdgeKind.Walk -> isOn(e.to)
            }
        }
    }

    private fun search(starts: List<Pair<Int, Double>>, goals: Set<Int>, allows: (Edge) -> Boolean): Search {
        val best = DoubleArray(nodes.size) { Double.POSITIVE_INFINITY }
        val prev = IntArray(nodes.size) { -1 }
        val prevEdge = arrayOfNulls<Edge>(nodes.size)
        val s = Search(best, prev, prevEdge)
        // Gleiche Kosten: kleinerer Knoten zuerst, damit das Ergebnis eindeutig ist
        val heap = java.util.PriorityQueue<Pair<Double, Int>>(compareBy({ it.first }, { it.second }))
        for ((j, t) in starts) if (t < best[j]) { best[j] = t; heap += t to j }
        while (heap.isNotEmpty()) {
            val (cost, node) = heap.poll()
            if (cost > best[node]) continue
            s.farthest = node
            if (node in goals) { s.reached = node; break }
            for (e in edges[node]) {
                if (!allows(e)) continue
                val c = cost + e.time
                if (c < best[e.to]) {
                    best[e.to] = c; prev[e.to] = node; prevEdge[e.to] = e
                    heap += c to e.to
                }
            }
        }
        return s
    }

    /** Schnellster Weg vom Standort zu einem der Zielknoten. null, wenn kein Weg existiert.
     *  [avoiding]: heute geschlossene Lifte und Pisten (`groupKey`). */
    fun route(start: GeoPoint, goals: List<Int>, ability: Ability, avoiding: Set<String> = emptySet()): List<Hop>? {
        if (goals.isEmpty()) return null
        val found = search(starts(start), goals.toHashSet(), ability, avoiding)
        val goal = found.reached ?: return null
        val hops = found.hops(goal, this)
        if (hops.isEmpty()) return listOf(Hop(start, nodes[goal].point, EdgeKind.Walk, GeoMath.distance(start, nodes[goal].point), 0.0))
        return hops
    }

    companion object {
        fun densify(line: List<GeoPoint>, elevations: List<Double>?, step: Double): List<Pair<GeoPoint, Double?>> {
            val out = ArrayList<Pair<GeoPoint, Double?>>()
            out += line[0] to elevations?.firstOrNull()
            for (i in 1 until line.size) {
                val a = line[i - 1]
                val b = line[i]
                val d = GeoMath.distance(a, b)
                val n = max(1, (d / step).toInt())
                for (k in 1..n) {
                    val f = k.toDouble() / n
                    val p = GeoPoint(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f)
                    val e = if (elevations != null && elevations.size == line.size) elevations[i - 1] + (elevations[i] - elevations[i - 1]) * f else null
                    out += p to e
                }
            }
            return out
        }
    }
}

/** Eine fertig geplante Route: Schritte („links auf Piste 14“, „Lift Pardatschgrat“) und die Linie. */
class SkiRoute(hops: List<SkiNetwork.Hop>, resort: Resort, val goalTitle: String) {
    enum class Turn { LEFT, RIGHT, STRAIGHT }

    data class Step(
        val index: Int,
        val kind: Kind,
        /** `groupKey` der Piste bzw. des Lifts; null beim Gehen. */
        val key: String?,
        val title: String,
        val distance: Double,
        val time: Double,
        /** Richtung beim Einbiegen. */
        val turn: Turn,
        /** Linie dieses Schritts. */
        val line: List<GeoPoint>,
        /** Strecke vom Routenanfang bis zum Beginn dieses Schritts, m. */
        val offset: Double,
    ) {
        sealed class Kind {
            data class Piste(val difficulty: PisteDifficulty) : Kind()
            data object Lift : Kind()
            data object Walk : Kind()
        }
    }

    val steps: List<Step>
    val line: List<GeoPoint>

    /** Strecke ab Start je Punkt von [line], m. */
    val cumulative: List<Double>

    val distance: Double get() = cumulative.lastOrNull() ?: 0.0
    val time: Double get() = steps.sumOf { it.time }
    val liftCount: Int get() = steps.count { it.kind == Step.Kind.Lift }

    override fun equals(other: Any?) = other is SkiRoute && other.line == line && other.goalTitle == goalTitle
    override fun hashCode() = line.hashCode() * 31 + goalTitle.hashCode()

    init {
        var steps = ArrayList<Step>()
        val line = ArrayList<GeoPoint>()
        val cumulative = ArrayList<Double>()
        fun append(p: GeoPoint) {
            val last = line.lastOrNull()
            if (last != null) {
                val d = GeoMath.distance(last, p)
                if (d <= 0.01) return
                cumulative += (cumulative.lastOrNull() ?: 0.0) + d
            } else {
                cumulative += 0.0
            }
            line += p
        }
        for (hop in hops) {
            val (key, kind, title) = when (val k = hop.kind) {
                is SkiNetwork.EdgeKind.Piste -> Triple(k.key, Step.Kind.Piste(k.difficulty), resort.titleForGroup(k.key))
                is SkiNetwork.EdgeKind.Lift -> Triple(k.key, Step.Kind.Lift, resort.titleForGroup(k.key))
                SkiNetwork.EdgeKind.Walk -> Triple(null, Step.Kind.Walk, "Zu Fuß / schieben")
            }
            if (line.isEmpty()) append(hop.from)
            val offsetBefore = cumulative.lastOrNull() ?: 0.0
            append(hop.to)
            val last = steps.lastOrNull()
            if (last != null && last.key == key && last.kind == kind) {
                steps[steps.size - 1] = last.copy(distance = last.distance + hop.distance, time = last.time + hop.time, line = last.line + hop.to)
            } else {
                steps += Step(steps.size, kind, key, title, hop.distance, hop.time, Turn.STRAIGHT, listOf(hop.from, hop.to), offsetBefore)
            }
        }
        // Kurze Geh-Stücke und kurze namenlose Verbindungen weglassen; Strecke und Zeit gehen in den Schritt davor.
        fun minor(s: Step): Boolean = when (s.kind) {
            Step.Kind.Walk -> s.distance < 80
            is Step.Kind.Piste -> s.distance < 250 && (s.key?.let { resort.pisteForGroup(it)?.ref }.isNullOrEmpty())
            Step.Kind.Lift -> false
        }
        if (steps.any { !minor(it) }) {
            val kept = ArrayList<Step>()
            for (s in steps) {
                val last = kept.lastOrNull()
                if (minor(s)) {
                    if (last != null) kept[kept.size - 1] = last.copy(distance = last.distance + s.distance, time = last.time + s.time, line = last.line + s.line)
                } else {
                    kept += s
                }
            }
            steps = kept
        }
        // Gleiche Piste nach einem weggelassenen Übergang wieder zusammenfügen
        val merged = ArrayList<Step>()
        for (s in steps) {
            val last = merged.lastOrNull()
            if (last != null && last.key != null && last.key == s.key) {
                merged[merged.size - 1] = last.copy(distance = last.distance + s.distance, time = last.time + s.time, line = last.line + s.line)
            } else {
                merged += s
            }
        }
        // Richtung beim Einbiegen aus dem Kurs davor und danach
        for (i in merged.indices) {
            var s = merged[i].copy(index = i)
            if (i > 0) {
                val before = merged[i - 1].line
                val after = s.line
                if (before.size >= 2 && after.size >= 2) {
                    val inBearing = GeoMath.bearing(before[max(0, before.size - 3)], before.last())
                    val outBearing = GeoMath.bearing(after[0], after[min(after.size - 1, 2)])
                    val delta = (outBearing - inBearing + 540) % 360 - 180
                    s = s.copy(turn = if (abs(delta) < 30) Turn.STRAIGHT else if (delta < 0) Turn.LEFT else Turn.RIGHT)
                }
            }
            merged[i] = s
        }
        this.steps = merged
        this.line = line
        this.cumulative = cumulative
    }

    companion object {
        /** Abstand zur Route, ab dem neu geplant wird, m (iOS `NavigationService.offRouteLimit`). */
        const val OFF_ROUTE_LIMIT = 40.0

        /** So weit voraus wird zuerst gesucht, m. */
        const val LOOK_AHEAD = 1500.0

        /** Vorwarnung vor dem nächsten Schritt, m. */
        const val CUE_DISTANCE = 100.0
    }

    /** Wo auf der Route man gerade ist. */
    data class Progress(
        /** Strecke ab Start bis zur nächstgelegenen Stelle der Route, m. */
        val along: Double,
        /** Abstand zur Route, m. */
        val offRoute: Double,
        val stepIndex: Int,
        /** Strecke bis zum Beginn des nächsten Schritts (null im letzten Schritt), m. */
        val toNext: Double?,
        val remaining: Double,
        val arrived: Boolean,
    )

    /**
     * Fortschritt für einen Standort. [hint] = bisherige Strecke, damit die Suche nicht zurückspringt. Gemessen wird zu den
     * Strecken zwischen den Punkten: Ein Lift hat nur Anfang und Ende (iOS 4.23).
     */
    fun progress(p: GeoPoint, hint: Double = 0.0): Progress {
        val projection = com.greg.skitracker.core.geo.LocalProjection(p)
        val xy = line.map { projection.project(it) }
        var nearAlong = 0.0; var nearD = Double.POSITIVE_INFINITY
        var anyAlong = 0.0; var anyD = Double.POSITIVE_INFINITY
        for (i in line.indices) {
            val from = max(i - 1, 0)
            val a = xy[from]; val b = xy[i]
            val dx = b.east - a.east; val dy = b.north - a.north; val length2 = dx * dx + dy * dy
            val t = if (length2 > 0) (-(a.east * dx + a.north * dy) / length2).coerceIn(0.0, 1.0) else 0.0
            val along = cumulative[from] + (cumulative[i] - cumulative[from]) * t
            if (along < hint - 150) continue
            val d = kotlin.math.hypot(a.east + t * dx, a.north + t * dy)
            if (d < anyD) { anyD = d; anyAlong = along }
            // Fährt eine Route zweimal denselben Lift, gilt der nächste, nicht der spätere.
            if (along <= hint + LOOK_AHEAD && d < nearD) { nearD = d; nearAlong = along }
        }
        val useNear = nearD <= anyD + 15
        val along = if (useNear) nearAlong else anyAlong
        val bestD = if (useNear) nearD else anyD
        val stepIndex = steps.indexOfLast { it.offset <= along + 1 }.let { if (it < 0) 0 else it }
        val toNext = if (stepIndex + 1 < steps.size) max(0.0, steps[stepIndex + 1].offset - along) else null
        val remaining = max(0.0, distance - along)
        return Progress(along, bestD, stepIndex, toNext, remaining, remaining < 40)
    }
}
