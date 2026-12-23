package com.greg.skitracker.core.crew

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.replay.ReplayParser
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import java.time.Instant
import java.time.format.DateTimeFormatter
import kotlinx.serialization.SerialName
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.contentOrNull
import com.greg.skitracker.core.analysis.SkiSeason
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

/** Datum als ISO 8601 in ganzen Sekunden (wie Swifts `.iso8601`). */
object IsoTimeSerializer : KSerializer<Time> {
    override val descriptor = PrimitiveSerialDescriptor("IsoTime", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Time) =
        encoder.encodeString(DateTimeFormatter.ISO_INSTANT.format(Instant.ofEpochSecond(Math.floor(value).toLong())))
    override fun deserialize(decoder: Decoder): Time = ReplayParser.parseIso(decoder.decodeString())
}

/**
 * Werte eines Fahrers, die seine Crew im Profil sieht: der Winter und der heutige Tag (wie `CrewStats` in `Crew.swift`,
 * seit iOS 4.3). Reist verschlüsselt im [CrewProfile] mit; der Server merkt nichts davon. Format in docs/formats.md.
 */
@Serializable(with = CrewStatsSerializer::class)
data class CrewStats(
    /** Jahr, in dem der Winter beginnt ([SkiSeason.startYear]). */
    val winter: Int,
    val days: Int = 0,
    val runs: Int = 0,
    /** Höhenmeter bergab, m. */
    val descent: Double = 0.0,
    val distance: Double = 0.0,
    /** m/s */
    val topSpeed: Double = 0.0,
    /** Gefahrene nummerierte Pisten (über alle Winter) und wie viele es gibt. */
    val pistes: Int = 0,
    val pisteTotal: Int = 0,
    /** Längster Sprung, s. */
    val longestAirtime: Double? = null,
    /** Tiefste Kurvenlage, Grad. */
    val maxLean: Double? = null,
    val today: Day? = null,
) {
    /** Ein einzelner Skitag. */
    data class Day(
        /** Kalendertag „2026-12-23“ beim Fahrer. */
        val day: String,
        val runs: Int = 0,
        /** m */
        val descent: Double = 0.0,
        /** m/s */
        val topSpeed: Double = 0.0,
    ) {
        companion object {
            fun of(date: Time, runs: Int, descent: Double, topSpeed: Double, zone: ZoneId = ZoneId.systemDefault()) =
                Day(key(date, zone), runs, round(descent), round(topSpeed * 100) / 100)

            fun key(date: Time, zone: ZoneId = ZoneId.systemDefault()): String {
                val d = Instant.ofEpochMilli((date * 1000).toLong()).atZone(zone)
                return "%04d-%02d-%02d".format(d.year, d.monthValue, d.dayOfMonth)
            }
        }
    }

    val completion: Double get() = if (pisteTotal > 0) min(1.0, pistes.toDouble() / pisteTotal) else 0.0
    val season: SkiSeason get() = SkiSeason(winter)

    /** Der heutige Tag; der von gestern zählt nicht mehr als „heute“. */
    fun today(now: Time, zone: ZoneId = ZoneId.systemDefault()): Day? = today?.takeIf { it.day == Day.key(now, zone) }

    /** Laufende Aufzeichnung dazurechnen. `today` enthält dann alles von heute. */
    fun addingLive(date: Time, runs: Int, descent: Double, distance: Double, topSpeed: Double, zone: ZoneId = ZoneId.systemDefault()): CrewStats {
        var s = this
        val season = SkiSeason.containing(date, zone).startYear
        if (season > winter) s = CrewStats(season, pistes = pistes, pisteTotal = pisteTotal)   // erster Tag eines neuen Winters
        val before = s.today(date, zone)
        return s.copy(
            days = s.days + (if (before == null) 1 else 0),
            runs = s.runs + runs,
            descent = round(s.descent + descent),
            distance = round(s.distance + distance),
            topSpeed = max(s.topSpeed, round(topSpeed * 100) / 100),
            today = Day.of(date, (before?.runs ?: 0) + runs, (before?.descent ?: 0.0) + descent, max(before?.topSpeed ?: 0.0, topSpeed), zone),
        )
    }
}

/**
 * Kurze Schlüssel wie iOS (`top`, `of`, `air`, `lean`) und tolerant begrenzt beim Lesen: Die Werte kommen von einem
 * anderen Gerät. Fehlende Werte fallen weg.
 */
object CrewStatsSerializer : KSerializer<CrewStats> {
    override val descriptor = JsonElement.serializer().descriptor

    private fun num(o: JsonObject, k: String, limit: Double): Double =
        min(max((o[k] as? JsonPrimitive)?.doubleOrNull ?: 0.0, 0.0), limit)
    private fun count(o: JsonObject, k: String) = num(o, k, 1_000_000.0).toInt()

    override fun deserialize(decoder: Decoder): CrewStats {
        val o = JsonElement.serializer().deserialize(decoder).jsonObject
        val winter = (o["winter"] as? JsonPrimitive)?.intOrNull ?: throw kotlinx.serialization.SerializationException("winter fehlt")
        val today = runCatching {
            val t = o["today"]?.jsonObject ?: return@runCatching null
            CrewStats.Day((t["day"] as JsonPrimitive).contentOrNull!!, count(t, "runs"), num(t, "descent", 100_000.0), num(t, "top", 100.0))
        }.getOrNull()
        return CrewStats(
            winter.coerceIn(2000, 2200), count(o, "days"), count(o, "runs"), num(o, "descent", 10_000_000.0), num(o, "distance", 100_000_000.0),
            num(o, "top", 100.0), count(o, "pistes"), count(o, "of"),
            if (o.containsKey("air")) num(o, "air", 60.0) else null, if (o.containsKey("lean")) num(o, "lean", 90.0) else null, today,
        )
    }

    override fun serialize(encoder: Encoder, value: CrewStats) {
        val m = LinkedHashMap<String, JsonElement>()
        m["winter"] = JsonPrimitive(value.winter); m["days"] = JsonPrimitive(value.days); m["runs"] = JsonPrimitive(value.runs)
        m["descent"] = JsonPrimitive(value.descent); m["distance"] = JsonPrimitive(value.distance); m["top"] = JsonPrimitive(value.topSpeed)
        m["pistes"] = JsonPrimitive(value.pistes); m["of"] = JsonPrimitive(value.pisteTotal)
        value.longestAirtime?.let { m["air"] = JsonPrimitive(it) }
        value.maxLean?.let { m["lean"] = JsonPrimitive(it) }
        value.today?.let { t ->
            m["today"] = JsonObject(mapOf("day" to JsonPrimitive(t.day), "runs" to JsonPrimitive(t.runs), "descent" to JsonPrimitive(t.descent), "top" to JsonPrimitive(t.topSpeed)))
        }
        JsonElement.serializer().serialize(encoder, JsonObject(m))
    }
}

/** Ein Fahrer in Rangliste und Vergleich: du, ein Freund aus der Crew oder der Beispielfreund. */
data class CrewRider(
    val id: String,
    val name: String,
    /** Farbe des Avatars als Hex („#3A5BF0“). */
    val color: String,
    /** null = noch keine Werte bekommen. */
    val stats: CrewStats?,
    /** Beispielfreund, der in der App mitfährt. */
    val isDemo: Boolean = false,
) {
    val initial: String get() = name.firstOrNull()?.uppercase() ?: "?"

    companion object {
        /** Du selbst. */
        const val ME = "me"
    }
}

/** Kopf-an-Kopf zweier Fahrer: je Wert, wer vorne liegt, und der Punktestand. */
class HeadToHead(me: CrewStats, friend: CrewStats) {
    enum class Metric { COMPLETION, DESCENT, TOP_SPEED, RUNS, AIRTIME, LEAN }

    data class Row(val metric: Metric, val mine: Double, val theirs: Double) {
        /** true = ich vorne, false = der andere, null = gleich. */
        val mineAhead: Boolean? get() = if (mine == theirs) null else mine > theirs
        val difference: Double get() = mine - theirs
    }

    val rows: List<Row> = buildList {
        val metrics = mutableListOf(Metric.COMPLETION, Metric.DESCENT, Metric.TOP_SPEED, Metric.RUNS)
        if (me.longestAirtime != null || friend.longestAirtime != null) metrics += Metric.AIRTIME
        if (me.maxLean != null || friend.maxLean != null) metrics += Metric.LEAN
        for (m in metrics) add(Row(m, CrewRanking.value(me, m), CrewRanking.value(friend, m)))
    }
    val myScore: Int get() = rows.count { it.mineAhead == true }
    val theirScore: Int get() = rows.count { it.mineAhead == false }
}

/** Rangliste: alle Fahrer nach einem Wert sortiert. */
object CrewRanking {
    /** Nur wer Werte aus dem neuesten Winter hat; sonst stünde der letzte Winter gegen drei Tage von diesem. */
    fun ranked(riders: List<CrewRider>, metric: HeadToHead.Metric): List<CrewRider> {
        val winter = riders.mapNotNull { it.stats?.winter }.maxOrNull()
        return riders.filter { it.stats != null && it.stats.winter == winter }.sortedByDescending { value(it.stats!!, metric) }
    }

    fun value(s: CrewStats, metric: HeadToHead.Metric): Double = when (metric) {
        HeadToHead.Metric.COMPLETION -> s.completion
        HeadToHead.Metric.DESCENT -> s.descent
        HeadToHead.Metric.TOP_SPEED -> s.topSpeed
        HeadToHead.Metric.RUNS -> s.runs.toDouble()
        HeadToHead.Metric.AIRTIME -> s.longestAirtime ?: 0.0
        HeadToHead.Metric.LEAN -> s.maxLean ?: 0.0
    }

    /** Freunde, die beim Pisten-Anteil vor mir liegen („Alex hat dich überholt“). */
    fun ahead(me: CrewRider, friends: List<CrewRider>): List<CrewRider> {
        val mine = me.stats?.completion ?: return emptyList()
        return friends.filter { (it.stats?.completion ?: 0.0) > mine }
    }
}
