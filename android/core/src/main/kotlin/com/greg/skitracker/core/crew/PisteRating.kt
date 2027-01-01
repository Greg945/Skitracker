package com.greg.skitracker.core.crew

import com.greg.skitracker.core.analysis.PisteCollection.Companion.naturalCompare
import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonEncoder
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.ZoneId
import kotlin.math.floor
import kotlin.math.round

/**
 * Bewertung einer Piste: Sterne, Eigenschaften und ein kurzer Kommentar (wie `PisteRating.swift`). Format in
 * `docs/formats.md`. Angelegt nur über [of], das begrenzt alle Werte.
 */
@ConsistentCopyVisibility
data class PisteRating private constructor(
    /** 1 bis 5 */
    val stars: Int,
    val tags: List<Tag>,
    val note: String?,
    /** Zuletzt geändert, s seit 1970. */
    val t: Double,
) {
    /** Bleibende Eigenschaften; wie sie heute ist, steht im [PisteReport]. */
    enum class Tag(val raw: String, val title: String) {
        VIEW("view", "Traumblick"),
        CARVING("carving", "Gut zum Carven"),
        WIDE("wide", "Schön breit"),
        VARIED("varied", "Abwechslungsreich"),
        EASYGOING("easygoing", "Gemütlich"),
        CROWDED("crowded", "Oft voll"),
        NARROW("narrow", "Eng"),
        FLAT("flat", "Zieht sich"),
        BUMPY("bumpy", "Oft buckelig"),
    }

    fun withoutNote() = copy(note = null)

    internal fun toJson(): JsonObject = buildJsonObject {
        if (tags.isNotEmpty()) put("g", buildJsonArray { tags.forEach { add(it.raw) } })
        note?.let { put("n", it) }
        put("s", stars)
        put("t", number(t))
    }

    companion object {
        const val MAX_NOTE = 100
        /** Emojis brauchen bis zu 25 Byte; alle Bewertungen zusammen müssen durch den Server passen. */
        const val MAX_NOTE_BYTES = 240

        fun of(stars: Int, tags: Collection<Tag> = emptyList(), note: String? = null, at: Time) =
            PisteRating(stars.coerceIn(1, 5), Tag.entries.filter { it in tags }, note?.let(::clean), round(at))

        /** Eine Zeile, höchstens [MAX_NOTE] Zeichen; leer = kein Kommentar. */
        fun clean(note: String): String? =
            CrewProfile.limit(note.trim().split(Regex("\\s+")).joinToString(" "), MAX_NOTE, MAX_NOTE_BYTES).trim().ifEmpty { null }

        /** Tolerant und begrenzt: Die Werte kommen auch von anderen Geräten und neueren Versionen. null = unlesbar. */
        internal fun fromJson(e: JsonElement): PisteRating? {
            val o = e as? JsonObject ?: return null
            val stars = o.double("s")?.takeIf { it in 1.0..5.0 } ?: return null
            val tags = (o["g"] as? JsonArray)?.mapNotNull { g -> Tag.entries.firstOrNull { it.raw == (g as? JsonPrimitive)?.content } }.orEmpty()
            return of(Math.round(stars).toInt(), tags, o.text("n"), 0.0).copy(t = o.double("t") ?: 0.0)
        }
    }
}

/** Wie eine Piste gerade ist. Zählt nur am selben Tag. [t] in s seit 1970. */
data class PisteReport(val condition: Condition, val t: Double) {
    enum class Condition(val raw: String, val title: String) {
        GROOMED("groomed", "Top präpariert"),
        POWDER("powder", "Pulver"),
        ICY("icy", "Eisig"),
        SLUSHY("slushy", "Sulzig"),
        MOGULS("moguls", "Buckel"),
        STONES("stones", "Steine"),
        CROWDED("crowded", "Sehr voll"),
    }

    /** Meldungen mit falsch gehender Uhr (mehr als eine Stunde voraus) zählen nicht. */
    fun isCurrent(now: Time, zone: ZoneId = ZoneId.systemDefault()): Boolean = day(t, zone) == day(now, zone) && t - now < 3600

    internal fun toJson(): JsonObject = buildJsonObject { put("c", condition.raw); put("t", number(t)) }

    companion object {
        fun of(condition: Condition, at: Time) = PisteReport(condition, round(at))
        private fun day(t: Double, zone: ZoneId) = Instant.ofEpochSecond(floor(t).toLong()).atZone(zone).toLocalDate()

        internal fun fromJson(e: JsonElement): PisteReport? {
            val o = e as? JsonObject ?: return null
            val c = Condition.entries.firstOrNull { it.raw == o.text("c") } ?: return null
            return PisteReport(c, o.double("t") ?: return null)
        }
    }
}

/** Ganze Sekunden ohne „.0“ und ohne Exponent, wie iOS sie schreibt. */
private fun number(t: Double): Number = if (t == floor(t)) t.toLong() else t
private fun JsonObject.double(k: String) = (this[k] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() }
private fun JsonObject.text(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content

/** Alle Bewertungen einer Person, je Piste (`Piste.groupKey`). */
@Serializable(with = RatingBook.Json::class)
data class RatingBook(
    val ratings: Map<String, PisteRating> = emptyMap(), val reports: Map<String, PisteReport> = emptyMap(),
    /** Beste Zeiten für den Vergleich. Nur in dem, was Freunde bekommen, nie in der eigenen Datei oder im Backup. */
    val times: Map<String, PisteTime> = emptyMap(),
) {
    val isEmpty: Boolean get() = ratings.isEmpty() && reports.isEmpty() && times.isEmpty()

    /** Was die Crew bekommt: ohne alte Meldungen und klein genug für den Server. null = nichts zu teilen. */
    fun shared(now: Time): RatingBook? {
        var book = copy(reports = reports.filterValues { it.isCurrent(now) })
        if (book.size > MAX_BYTES) {
            // Passt es nicht, fallen zuerst die ältesten Zeiten weg, dann die ältesten Kommentare, dann die ältesten Bewertungen.
            for (key in times.entries.sortedWith(compareBy({ it.value.t }, { it.key })).map { it.key }) {
                if (book.size <= MAX_BYTES) break
                book = book.copy(times = book.times - key)
            }
            val oldest = ratings.entries.sortedWith(compareBy({ it.value.t }, { it.key })).map { it.key }
            for (key in oldest) {
                val r = book.ratings[key]?.takeIf { it.note != null } ?: continue
                if (book.size <= MAX_BYTES) break
                book = book.copy(ratings = book.ratings + (key to r.withoutNote()))
            }
            for (key in oldest) {
                if (book.size <= MAX_BYTES) break
                book = book.copy(ratings = book.ratings - key)
            }
        }
        return book.takeIf { !it.isEmpty }
    }

    private val size: Int get() = toJson().toString().toByteArray().size

    /** Aus einem Backup dazunehmen: Je Piste gilt die neuere Bewertung. Dazu, wie viele neu oder neuer waren. */
    fun merging(other: RatingBook): Pair<RatingBook, Int> {
        val newer = other.ratings.filter { (key, r) -> r.t > (ratings[key]?.t ?: -1.0) }
        val newerReports = other.reports.filter { (key, r) -> r.t > (reports[key]?.t ?: -1.0) }
        return RatingBook(ratings + newer, reports + newerReports) to newer.size
    }

    fun toJson(): JsonObject = buildJsonObject {
        put("ratings", JsonObject(ratings.toSortedMap().mapValues { it.value.toJson() }))
        put("reports", JsonObject(reports.toSortedMap().mapValues { it.value.toJson() }))
        if (times.isNotEmpty()) put("times", JsonObject(times.toSortedMap().mapValues { it.value.toJson() }))
    }

    object Json : KSerializer<RatingBook> {
        override val descriptor: SerialDescriptor = JsonElement.serializer().descriptor
        override fun serialize(encoder: Encoder, value: RatingBook) = (encoder as JsonEncoder).encodeJsonElement(value.toJson())
        override fun deserialize(decoder: Decoder): RatingBook = fromJson((decoder as JsonDecoder).decodeJsonElement())
    }

    companion object {
        /**
         * Der Server nimmt höchstens 32.000 Zeichen (`RATINGS_BLOB` in server/src/index.ts). Verschlüsselt und als Base64
         * wird aus 3 Byte 4 Zeichen, dazu 28 Byte für Nonce und Prüfsumme.
         */
        const val MAX_BYTES = 32_000 / 4 * 3 - 28

        /** Eine unlesbare Bewertung (z. B. aus einer neueren Version) darf die anderen nicht mitreißen. */
        fun fromJson(e: JsonElement): RatingBook {
            val o = e as? JsonObject ?: return RatingBook()
            fun <T : Any> read(k: String, f: (JsonElement) -> T?): Map<String, T> =
                (o[k] as? JsonObject)?.mapNotNull { (key, v) -> f(v)?.let { key to it } }?.toMap().orEmpty()
            return RatingBook(read("ratings", PisteRating::fromJson), read("reports", PisteReport::fromJson), read("times", PisteTime::fromJson))
        }
    }
}

/** Bewertungen von dir und deiner Crew zusammen. */
class CrewRatings(val books: List<Pair<Rater, RatingBook>>) {
    data class Rater(
        /** [ME] = du. */
        val id: String,
        val name: String,
        val color: String,
        /** Beispielfreund „Alex“. */
        val isDemo: Boolean = false,
    ) {
        val isMe: Boolean get() = id == ME
        val initial: String get() = name.firstOrNull()?.uppercase() ?: "?"
    }

    data class Entry(val rater: Rater, val rating: PisteRating)
    data class Report(val rater: Rater, val report: PisteReport)

    data class Summary(
        /** `Piste.groupKey` */
        val key: String,
        val average: Double,
        val count: Int,
        /** Häufigste Eigenschaften, höchstens drei. */
        val tags: List<PisteRating.Tag>,
    )

    /** Einzelne Bewertungen einer Piste: du zuerst, dann die neuesten. */
    fun entries(key: String): List<Entry> = books.mapNotNull { (rater, book) -> book.ratings[key]?.let { Entry(rater, it) } }
        .sortedWith(compareByDescending<Entry> { it.rater.isMe }.thenByDescending { it.rating.t }.thenBy { it.rater.name })

    /** Meldungen von heute, die neueste zuerst. */
    fun reports(key: String, now: Time): List<Report> = books.mapNotNull { (rater, book) -> book.reports[key]?.let { Report(rater, it) } }
        .filter { it.report.isCurrent(now) }.sortedByDescending { it.report.t }

    fun summary(key: String): Summary? {
        val ratings = books.mapNotNull { it.second.ratings[key] }
        if (ratings.isEmpty()) return null
        val counts = ratings.flatMap { it.tags }.groupingBy { it }.eachCount()
        // Stabil sortiert: bei Gleichstand in der festen Reihenfolge
        val tags = PisteRating.Tag.entries.filter { it in counts }.sortedByDescending { counts[it] }
        return Summary(key, ratings.sumOf { it.stars }.toDouble() / ratings.size, ratings.size, tags.take(3))
    }

    /** Bestenliste: nach Schnitt, bei gleichem Schnitt zählen mehr Stimmen, dann die Nummer. */
    fun ranking(): List<Summary> = books.flatMap { it.second.ratings.keys }.toSet().mapNotNull(::summary)
        .sortedWith(compareByDescending<Summary> { it.average }.thenByDescending { it.count }.thenComparing { a, b -> naturalCompare(a.key, b.key) })

    /** Nur die Bewertungen einer Person. */
    fun of(raterID: String) = CrewRatings(books.filter { it.first.id == raterID })

    /** Was Freunde mögen und du noch nicht gefahren bist. Der Schnitt zählt nur die Freunde. */
    fun tips(undriven: Set<String>): List<Summary> {
        val mine = books.firstOrNull { it.first.isMe }?.second
        return CrewRatings(books.filter { !it.first.isMe }).ranking()
            .filter { it.average >= TIP_AVERAGE && it.key in undriven && mine?.ratings?.get(it.key) == null }
    }

    companion object {
        const val ME = CrewRider.ME
        /** Ab diesem Schnitt gilt eine Piste als Tipp. */
        const val TIP_AVERAGE = 4.0
    }
}
