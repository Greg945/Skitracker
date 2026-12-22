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
import java.util.UUID
import kotlin.math.min

/** Datum als ISO 8601 in ganzen Sekunden (wie Swifts `.iso8601`). */
object IsoTimeSerializer : KSerializer<Time> {
    override val descriptor = PrimitiveSerialDescriptor("IsoTime", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Time) =
        encoder.encodeString(DateTimeFormatter.ISO_INSTANT.format(Instant.ofEpochSecond(Math.floor(value).toLong())))
    override fun deserialize(decoder: Decoder): Time = ReplayParser.parseIso(decoder.decodeString())
}

/**
 * Visitenkarte eines Fahrers für die Crew (Freunde ohne Server), wie `Crew.swift`: Name, Saisonsummen,
 * Bestwerte und gefahrene Pisten. Wird als `.skicrew`-Datei (JSON) verschickt. Format in docs/formats.md.
 */
@Serializable
data class CrewCard(
    val format: Int = CURRENT_FORMAT,
    /** UUID als Text (Großbuchstaben wie iOS). */
    val id: String,
    val name: String,
    /** Farbe des Avatars als Hex („#3A5BF0“). */
    val color: String = "#3A5BF0",
    /** Stand der Werte. */
    @Serializable(with = IsoTimeSerializer::class) val updated: Time = -978_307_200.0 - 63_113_904_000.0,
    val resortID: String = "",
    val days: Int = 0,
    val runs: Int = 0,
    /** Höhenmeter bergab, m. */
    val descent: Double = 0.0,
    val distance: Double = 0.0,
    /** m/s */
    val topSpeed: Double = 0.0,
    /** Längster Sprung, s. */
    val longestAirtime: Double? = null,
    /** Tiefste Kurvenlage, Grad. */
    val maxLean: Double? = null,
    /** Härtester Schwung, g. */
    val maxG: Double? = null,
    /** Gefahrene Pisten (`Piste.groupKey`). */
    val pistes: List<String> = emptyList(),
    /** Anzahl der nummerierten Pisten des Skigebiets (für den Anteil). */
    val pisteTotal: Int = 0,
    /** Beispielfreund, der in der App mitfährt (nicht importiert). */
    val isDemo: Boolean = false,
) {
    val completion: Double get() = if (pisteTotal > 0) min(1.0, pistes.size.toDouble() / pisteTotal) else 0.0
    val initial: String get() = name.firstOrNull()?.uppercase() ?: "?"

    /** JSON mit sortierten Schlüsseln, eingerückt (wie iOS). */
    fun encoded(): ByteArray {
        val obj = writer.encodeToJsonElement(serializer(), this) as kotlinx.serialization.json.JsonObject
        return pretty.encodeToString(kotlinx.serialization.json.JsonObject.serializer(), kotlinx.serialization.json.JsonObject(obj.toSortedMap())).toByteArray()
    }

    class NewerFormat : Exception("Die Crew-Karte stammt aus einer neueren App-Version.")

    companion object {
        const val FILE_EXTENSION = "skicrew"
        const val CURRENT_FORMAT = 1

        private val writer = Json { encodeDefaults = true; explicitNulls = false }
        private val pretty = Json { prettyPrint = true }
        private val reader = Json { ignoreUnknownKeys = true; coerceInputValues = true }

        fun create(name: String, color: String, updated: Time, resortID: String, id: String = UUID.randomUUID().toString().uppercase()) =
            CrewCard(id = id, name = name, color = color, updated = updated, resortID = resortID)

        /** Tolerant: fehlende Felder bekommen Standardwerte. */
        fun decode(data: ByteArray): CrewCard {
            val card = reader.decodeFromString(serializer(), String(data))
            if (card.format > CURRENT_FORMAT) throw NewerFormat()
            return card
        }
    }
}

/** Kopf-an-Kopf zweier Fahrer: je Wert, wer vorne liegt, und der Punktestand. */
class HeadToHead(me: CrewCard, friend: CrewCard) {
    enum class Metric { COMPLETION, DESCENT, TOP_SPEED, RUNS, AIRTIME, LEAN }

    data class Row(val metric: Metric, val mine: Double, val theirs: Double) {
        /** true = ich vorne, false = der andere, null = gleich. */
        val mineAhead: Boolean? get() = if (mine == theirs) null else mine > theirs
        val difference: Double get() = mine - theirs
    }

    val rows: List<Row> = buildList {
        add(Row(Metric.COMPLETION, me.completion, friend.completion))
        add(Row(Metric.DESCENT, me.descent, friend.descent))
        add(Row(Metric.TOP_SPEED, me.topSpeed, friend.topSpeed))
        add(Row(Metric.RUNS, me.runs.toDouble(), friend.runs.toDouble()))
        if (me.longestAirtime != null || friend.longestAirtime != null) add(Row(Metric.AIRTIME, me.longestAirtime ?: 0.0, friend.longestAirtime ?: 0.0))
        if (me.maxLean != null || friend.maxLean != null) add(Row(Metric.LEAN, me.maxLean ?: 0.0, friend.maxLean ?: 0.0))
    }
    val myScore: Int get() = rows.count { it.mineAhead == true }
    val theirScore: Int get() = rows.count { it.mineAhead == false }
}

/** Rangliste: alle Karten nach einem Wert sortiert. */
object CrewRanking {
    fun ranked(cards: List<CrewCard>, metric: HeadToHead.Metric): List<CrewCard> = cards.sortedByDescending { value(it, metric) }

    fun value(c: CrewCard, metric: HeadToHead.Metric): Double = when (metric) {
        HeadToHead.Metric.COMPLETION -> c.completion
        HeadToHead.Metric.DESCENT -> c.descent
        HeadToHead.Metric.TOP_SPEED -> c.topSpeed
        HeadToHead.Metric.RUNS -> c.runs.toDouble()
        HeadToHead.Metric.AIRTIME -> c.longestAirtime ?: 0.0
        HeadToHead.Metric.LEAN -> c.maxLean ?: 0.0
    }

    /** Freunde, die beim Pisten-Anteil vor mir liegen („Alex hat dich überholt“). */
    fun ahead(me: CrewCard, friends: List<CrewCard>) = friends.filter { it.resortID == me.resortID && it.completion > me.completion }
}
