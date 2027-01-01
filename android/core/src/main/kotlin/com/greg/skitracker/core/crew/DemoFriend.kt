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
        /** Werte des Beispielfreunds, so gewählt, dass er knapp vor dir liegt (Wettkampf!). */
        fun rider(me: CrewStats?, pisteTotal: Int, now: Time): CrewRider {
            val mine = me ?: CrewStats(com.greg.skitracker.core.analysis.SkiSeason.containing(now).startYear)
            val s = CrewStats(
                winter = mine.winter, pisteTotal = pisteTotal,
                // Etwa 35 % der Pisten oder 3 mehr als du, je nachdem was größer ist.
                pistes = min(pisteTotal, max((pisteTotal * 0.35).toInt(), mine.pistes + 3)),
                days = max(4, mine.days + 1), runs = max(42, mine.runs + 5),
                descent = max(18_400.0, kotlin.math.round(mine.descent * 0.9)), distance = max(96_000.0, kotlin.math.round(mine.distance * 0.95)),
                topSpeed = 77.1 / 3.6, longestAirtime = 1.2, maxLean = 48.0,
                today = CrewStats.Day.of(now, 6, 2_900.0, 19.2),
            )
            return CrewRider(DEMO_ID, NAME, COLOR, s, isDemo = true)
        }

        const val NAME = "Alex"
        const val COLOR = "#7A5CFF"

        /**
         * Beispiel-Bewertungen (Gregs Wunsch vom 25.12.2026): Meinungen einer erfundenen Person. Bewusst ohne
         * „Zustand heute“, denn danach richtet man sich vielleicht wirklich.
         */
        fun ratings(now: Time): RatingBook {
            val zone = java.time.ZoneId.systemDefault()
            val today = java.time.Instant.ofEpochSecond(now.toLong()).atZone(zone).toLocalDate().atStartOfDay(zone).toEpochSecond().toDouble()
            fun r(stars: Int, tags: List<PisteRating.Tag>, daysAgo: Int, note: String? = null) = PisteRating.of(stars, tags, note, today - daysAgo * 24 * 3600.0)
            return RatingBook(
                mapOf(
                    "piste:1" to r(4, listOf(PisteRating.Tag.VARIED), 1, "Zum Schluss des Tages immer schön"),
                    "piste:2" to r(3, listOf(PisteRating.Tag.EASYGOING, PisteRating.Tag.CROWDED), 1),
                    "piste:5" to r(4, listOf(PisteRating.Tag.CARVING, PisteRating.Tag.WIDE), 2),
                    "piste:7" to r(5, listOf(PisteRating.Tag.CARVING), 2, "Mein Favorit für die erste Abfahrt"),
                    "piste:8" to r(3, listOf(PisteRating.Tag.EASYGOING, PisteRating.Tag.FLAT), 3),
                    "piste:11" to r(5, listOf(PisteRating.Tag.VIEW, PisteRating.Tag.VARIED), 3, "Unbedingt einmal fahren!"),
                    "piste:13" to r(2, listOf(PisteRating.Tag.BUMPY, PisteRating.Tag.NARROW), 4, "Nicht mein Fall"),
                    "piste:24" to r(4, listOf(PisteRating.Tag.CARVING), 4),
                    "piste:36" to r(4, listOf(PisteRating.Tag.VIEW), 5),
                    "piste:40" to r(5, listOf(PisteRating.Tag.WIDE, PisteRating.Tag.CARVING), 6, "Da könnte ich den ganzen Tag bleiben"),
                    "piste:62" to r(3, listOf(PisteRating.Tag.EASYGOING), 7),
                    "piste:80" to r(5, listOf(PisteRating.Tag.VIEW, PisteRating.Tag.VARIED), 7, "Lange Abfahrt, macht richtig Laune"),
                ),
            )
        }

        /** Zeiten von Alex auf den bewerteten Pisten, oben flott und unten gemütlich. */
        fun times(course: PisteTime.Course, now: Time): Map<String, PisteTime> {
            val ratings = ratings(now).ratings
            return ratings.keys.sorted().mapIndexedNotNull { n, key ->
                val length = course.line(key)?.length ?: return@mapIndexedNotNull null
                val pace = length / PisteTime.STATIONS / (8.5 + n % 4)   // s je Abschnitt bei 31 bis 41 km/h
                var t = 0.0
                val splits = listOf(0) + (1 until PisteTime.STATIONS).map { t += pace * (0.85 + 0.035 * it); Math.round(t * 10).toInt() }
                key to PisteTime(ratings.getValue(key).t.toLong(), 52 + 3 * (n % 4), Math.round(length).toInt(), 0, splits)
            }.toMap()
        }

        /** Stabiler Hash wie auf iOS (djb2 über UTF-8, 64 Bit mit Überlauf). */
        fun stableHash(s: String): Long {
            var h = 5381L
            for (b in s.toByteArray()) h = h * 33 + (b.toInt() and 0xFF)
            return h
        }
    }
}
