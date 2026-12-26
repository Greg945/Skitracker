package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import java.text.NumberFormat
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Persönliche Rekorde über alle Skitage. Gegenstück zu `Core/Analysis/Records.swift`. */
class RecordBook(days: List<DayInput>) {
    data class Entry(
        val kind: Kind,
        /** m/s, m oder Anzahl, je nach Art. */
        val value: Double,
        val dayID: String,
        val date: Double,
        val segment: Segment? = null,
    ) {
        enum class Kind { TOP_SPEED, FASTEST_RUN, LONGEST_RUN, BIGGEST_RUN_DESCENT, MOST_DESCENT_DAY, MOST_RUNS_DAY, HIGHEST_POINT }
    }

    data class PisteBest(
        val count: Int = 0,
        val topSpeed: Double = 0.0,
        val bestAverage: Double? = null,
        val bestAverageDate: Double? = null,
    )

    private val entries = mutableMapOf<Entry.Kind, Entry>()
    val pistes = mutableMapOf<String, PisteBest>()
    val lifts = mutableMapOf<String, Int>()
    var totalDescent = 0.0
        private set
    var runCount = 0
        private set

    init {
        for (day in days) {
            val summary = DaySummary(day.segments)
            runCount += summary.runs.size
            val dayDescent = day.descent ?: summary.runs.sumOf { it.descent }
            totalDescent += dayDescent
            consider(Entry.Kind.MOST_DESCENT_DAY, dayDescent, day)
            consider(Entry.Kind.MOST_RUNS_DAY, summary.runs.size.toDouble(), day)
            day.maxAltitude?.let { consider(Entry.Kind.HIGHEST_POINT, it, day) }
            for (run in summary.runs) {
                consider(Entry.Kind.TOP_SPEED, run.maxSpeed, day, run)
                consider(Entry.Kind.LONGEST_RUN, run.distance, day, run)
                consider(Entry.Kind.BIGGEST_RUN_DESCENT, run.descent, day, run)
                if (run.distance >= MIN_RUN_DISTANCE) consider(Entry.Kind.FASTEST_RUN, run.averageSpeed, day, run)
            }
            for ((key, count) in summary.pisteCounts) {
                val b = pistes[key] ?: PisteBest()
                pistes[key] = b.copy(count = b.count + count)
            }
            for ((key, count) in summary.liftCounts) lifts[key] = (lifts[key] ?: 0) + count
            for (match in summary.runs.flatMap { it.matches ?: emptyList() }) {
                val key = match.key ?: continue
                var best = pistes[key] ?: PisteBest()
                best = best.copy(topSpeed = max(best.topSpeed, match.maxSpeed ?: 0.0))
                val avg = match.averageSpeed
                if (match.distance >= MIN_PISTE_DISTANCE && avg != null && avg > (best.bestAverage ?: 0.0)) {
                    best = best.copy(bestAverage = avg, bestAverageDate = day.date)
                }
                pistes[key] = best
            }
        }
    }

    fun entry(kind: Entry.Kind): Entry? = entries[kind]

    /** Rekorde in fester Reihenfolge (nur vorhandene). */
    val orderedEntries: List<Entry> get() = Entry.Kind.entries.mapNotNull { entries[it] }

    private fun consider(kind: Entry.Kind, value: Double, day: DayInput, segment: Segment? = null) {
        if (value <= 0 || value <= (entries[kind]?.value ?: 0.0)) return
        entries[kind] = Entry(kind, value, day.id, day.date, segment)
    }

    companion object {
        const val MIN_RUN_DISTANCE = 500.0
        const val MIN_PISTE_DISTANCE = 200.0
    }
}

/** „Ischgl komplett“: welche nummerierten Pisten schon gefahren wurden, plus Abzeichen. */
class PisteCollection(private val resort: Resort, private val records: RecordBook) {
    enum class Level {
        BLUE, RED, BLACK, ROUTE;

        companion object {
            fun of(d: PisteDifficulty): Level? = when (d) {
                PisteDifficulty.NOVICE, PisteDifficulty.EASY -> BLUE
                PisteDifficulty.INTERMEDIATE -> RED
                PisteDifficulty.ADVANCED, PisteDifficulty.EXPERT -> BLACK
                PisteDifficulty.FREERIDE, PisteDifficulty.EXTREME -> ROUTE
                PisteDifficulty.UNKNOWN -> null
            }
        }
    }

    data class Item(
        val key: String,
        val ref: String,
        val title: String,
        val level: Level?,
        val difficulty: PisteDifficulty,
        val count: Int,
    ) {
        val driven: Boolean get() = count > 0
    }

    /** [icon] ist ein neutraler Name (first, circle, diamond, seal, mountain, flag, descent), die App wählt das Symbol. */
    data class Badge(
        val id: String,
        val title: String,
        val detail: String,
        val icon: String,
        val achieved: Boolean,
        val progress: Double? = null,
    )

    var items: List<Item>
        private set
    val badges: List<Badge>

    /**
     * Dieselbe Sammlung mit den Pisten des laufenden Skitags dazu, sonst gälten sie bis zum Beenden als „noch nicht gefahren“
     * (wie iOS 4.39). Die Abzeichen bleiben, sie zählen fertige Tage.
     */
    fun adding(today: Map<String, Int>): PisteCollection = PisteCollection(resort, records).also { c ->
        c.items = items.map { it.copy(count = it.count + (today[it.key] ?: 0)) }
    }

    val drivenCount: Int get() = items.count { it.driven }
    val progress: Double get() = if (items.isEmpty()) 0.0 else drivenCount.toDouble() / items.size

    fun items(level: Level) = items.filter { it.level == level }

    init {
        val byKey = numberedPistes(resort)
        items = byKey.map { (key, p) ->
            Item(key, p.ref!!, p.title, Level.of(p.difficulty), p.difficulty, records.pistes[key]?.count ?: 0)
        }.sortedWith { a, b -> naturalCompare(a.ref, b.ref) }

        val drivenCount = items.count { it.driven }
        val progress = if (items.isEmpty()) 0.0 else drivenCount.toDouble() / items.size
        val badges = mutableListOf<Badge>()
        badges.add(Badge("first", "Erste Abfahrt", "Die erste aufgezeichnete Abfahrt", "first", records.runCount > 0))
        for ((level, title, icon) in listOf(
            Triple(Level.BLUE, "Alle blauen Pisten", "circle"),
            Triple(Level.RED, "Alle roten Pisten", "circle"),
            Triple(Level.BLACK, "Alle schwarzen Pisten", "diamond"),
        )) {
            val all = byKey.values.filter { Level.of(it.difficulty) == level }
            if (all.isEmpty()) continue
            val done = items.count { it.level == level && it.driven }
            badges.add(
                Badge(
                    "all-${level.name.lowercase()}", title, "$done von ${all.size}", icon,
                    done == all.size, done.toDouble() / all.size,
                ),
            )
        }
        badges.add(
            Badge(
                "complete", "Alle Pisten", "$drivenCount von ${items.size} Pisten", "seal",
                items.isNotEmpty() && drivenCount == items.size, progress,
            ),
        )
        resort.lifts.filter { it.topElevation != null }.maxByOrNull { it.topElevation!! }?.let { top ->
            val highest = resort.lifts.filter { (it.topElevation ?: 0.0) >= top.topElevation!! - 20 }
            val done = highest.any { records.lifts[it.groupKey] != null }
            badges.add(
                Badge(
                    "summit", "Ganz oben",
                    "Mit dem höchsten Lift fahren (${top.title}, ${top.topElevation!!.roundToInt()} m)", "mountain", done,
                ),
            )
        }
        for (region in resort.manifest.regions ?: emptyList()) {
            val done = resort.lifts.any { region.contains(it) && records.lifts[it.groupKey] != null }
            badges.add(
                Badge(
                    "region-${region.id}", "Abstecher nach ${region.name}", "Einen Lift in ${region.name} nehmen",
                    "flag", done,
                ),
            )
        }
        val goal = 10_000.0
        val nf = NumberFormat.getIntegerInstance(Locale.GERMANY)
        badges.add(
            Badge(
                "descent-10k", "10.000 Höhenmeter",
                "${nf.format(min(records.totalDescent, goal).roundToInt())} von ${nf.format(goal.toInt())} m bergab",
                "descent", records.totalDescent >= goal, min(records.totalDescent / goal, 1.0),
            ),
        )
        this.badges = badges
    }

    companion object {
        /**
         * Die Pisten, die überall in der App als „Pisten des Skigebiets“ gezählt werden: mit Nummer, ohne
         * Verbindungswege. Je Nummer der längste Weg.
         */
        fun numberedPistes(resort: Resort): Map<String, com.greg.skitracker.core.domain.Piste> {
            val byKey = mutableMapOf<String, com.greg.skitracker.core.domain.Piste>()
            for (p in resort.pistes) {
                if (p.isArea || p.isConnection || p.ref.isNullOrEmpty()) continue
                val old = byKey[p.groupKey]
                if (old != null && old.length >= p.length) continue
                byKey[p.groupKey] = p
            }
            return byKey
        }

        /** Wie `localizedStandardCompare`: Zahlen in Texten als Zahlen vergleichen („2“ < „10“). */
        fun naturalCompare(a: String, b: String): Int {
            val re = Regex("""\d+|\D+""")
            val pa = re.findAll(a.lowercase()).map { it.value }.toList()
            val pb = re.findAll(b.lowercase()).map { it.value }.toList()
            for (i in 0 until minOf(pa.size, pb.size)) {
                val x = pa[i]
                val y = pb[i]
                val c = if (x[0].isDigit() && y[0].isDigit()) {
                    x.toBigInteger().compareTo(y.toBigInteger())
                } else {
                    x.compareTo(y)
                }
                if (c != 0) return c
            }
            return pa.size - pb.size
        }
    }
}

/**
 * Deine Statistik zu einer Piste oder einem Lift über alle Skitage. [fullLength]: Länge der längsten durchgehenden Abfahrt der
 * Piste ([PisteProfile.fullLength]), m; nur Fahrten über fast diese Strecke bekommen eine Bestzeit.
 */
class ElementStats(val key: String, days: List<DayInput>, private val fullLength: Double? = null) {
    data class Ride(
        val dayID: String,
        val start: Double,
        val duration: Double,
        val distance: Double,
        val maxSpeed: Double,
        val wait: Double?,
        val segment: Segment,
    ) {
        val averageSpeed: Double get() = if (duration > 0) distance / duration else 0.0
    }

    val isLift = key.startsWith("lift:")

    /** Neueste zuerst. */
    val rides: List<Ride> = days.flatMap { day ->
        day.segments.mapNotNull { ride(it, day.id, day.segments) }
    }.sortedByDescending { it.start }

    private fun ride(segment: Segment, dayID: String, segments: List<Segment>): Ride? {
        if (isLift) {
            if (segment.kind != SegmentKind.LIFT || segment.primaryKey != key) return null
            return Ride(
                dayID, segment.start, segment.duration, segment.distance, segment.maxSpeed,
                DaySummary.waitBefore(segment, segments) ?: 0.0, segment,
            )
        }
        if (segment.kind != SegmentKind.RUN) return null
        val parts = (segment.matches ?: emptyList()).filter { it.key == key }
        if (parts.isEmpty()) return null
        val distance = parts.sumOf { it.distance }
        val duration = parts.sumOf { p ->
            p.duration ?: if (segment.distance > 0) segment.duration * p.distance / segment.distance else 0.0
        }
        val maxSpeed = parts.mapNotNull { it.maxSpeed }.maxOrNull() ?: segment.maxSpeed
        return Ride(dayID, segment.start, duration, distance, maxSpeed, null, segment)
    }

    val count: Int get() = rides.size
    val dayCount: Int get() = rides.map { it.dayID }.toSet().size
    val lastRide: Ride? get() = rides.firstOrNull()
    val firstRide: Ride? get() = rides.lastOrNull()
    val topSpeed: Ride? get() = rides.maxByOrNull { it.maxSpeed }
    val totalDistance: Double get() = rides.sumOf { it.distance }
    val totalTime: Double get() = rides.sumOf { it.duration }

    val fastestAverage: Ride? get() = comparableRides.maxByOrNull { it.averageSpeed }
    val fastestTime: Ride? get() = comparableRides.minByOrNull { it.duration }
    val averageTime: Double?
        get() = comparableRides.takeIf { it.isNotEmpty() }?.let { r -> r.sumOf { it.duration } / r.size }

    /**
     * Fahrten, die sich vergleichen lassen: über mindestens [FULL_SHARE] der ganzen Piste, sonst hätte ein gestreiftes Stück die
     * Bestzeit. Ohne bekannte Länge über mindestens die Hälfte der üblichen Strecke (Median).
     */
    private val comparableRides: List<Ride>
        get() {
            if (fullLength != null) return rides.filter { it.distance >= fullLength * FULL_SHARE && it.duration > 0 }
            val typical = rides.map { it.distance }.sorted().drop(rides.size / 2).firstOrNull() ?: 0.0
            return rides.filter { it.distance >= typical * 0.5 && it.duration > 0 }
        }

    val waits: List<Double> get() = rides.mapNotNull { it.wait }
    val averageWait: Double? get() = waits.takeIf { it.isNotEmpty() }?.average()
    val longestWait: Double? get() = waits.maxOrNull()
    val averageRideTime: Double? get() = if (rides.isEmpty()) null else totalTime / rides.size
    val totalAscent: Double get() = rides.sumOf { it.segment.ascent }

    companion object {
        /** So viel der ganzen Piste muss eine Fahrt für Bestzeit und Durchschnitte abdecken. */
        const val FULL_SHARE = 0.8
    }
}
