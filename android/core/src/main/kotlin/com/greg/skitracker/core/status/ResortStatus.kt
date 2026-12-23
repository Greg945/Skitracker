package com.greg.skitracker.core.status

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Welche Lifte und Pisten gerade offen sind, laut ischgl.com (wie `ResortStatus.swift`). Kein amtlicher Dienst: Die
 * Seite wird gelesen, wie sie ist; passt sie nicht mehr, gibt es keinen Stand statt eines falschen.
 */
@Serializable
data class ResortStatus(
    /** Wann die App geladen hat. */
    val fetched: Time,
    /** „Letztes Update“ auf der Seite selbst, falls angegeben. */
    val updated: Time? = null,
    /** Schlüssel `Lift.groupKey` bzw. `Piste.groupKey`. */
    val lifts: Map<String, LiftState>,
    val pistes: Map<String, State>,
) {
    @Serializable
    enum class State { @SerialName("open") OPEN, @SerialName("closed") CLOSED, @SerialName("partly") PARTLY }

    /** Betriebszeiten in Minuten ab Mitternacht (Ortszeit des Skigebiets). */
    @Serializable
    data class Hours(val opens: Int, val closes: Int)

    @Serializable
    data class LiftState(val isOpen: Boolean, val hours: Hours? = null)

    /** Der Zeitpunkt, der in der App als „Stand“ steht. */
    val asOf: Time get() = updated ?: fetched

    fun isFresh(now: Time): Boolean {
        val age = now - asOf
        return age > -600 && age < MAX_AGE && now - fetched < MAX_AGE
    }

    val openLifts: Int get() = lifts.values.count { it.isOpen }
    val openPistes: Int get() = pistes.values.count { it != State.CLOSED }

    fun state(groupKey: String): State? {
        lifts[groupKey]?.let { return if (it.isOpen) State.OPEN else State.CLOSED }
        return pistes[groupKey]
    }

    /** Alles, was ganz geschlossen ist (für die Navigation; teilweise offene Pisten bleiben erlaubt). */
    val closedGroups: Set<String>
        get() = lifts.filterValues { !it.isOpen }.keys + pistes.filterValues { it == State.CLOSED }.keys

    companion object {
        const val SOURCE = "ischgl.com"
        const val PAGE = "https://www.ischgl.com/en/winter/silvretta-arena/open-facilities"
        /** Danach zählt der Stand nicht mehr für die Navigation und wird als alt gezeigt, s. */
        const val MAX_AGE = 3 * 3600.0
    }
}

/**
 * Liest die Seite „Offene Anlagen“ von ischgl.com. Je Bahn ein Block mit Status, Nummer, Betriebszeiten und
 * darunter die Pisten mit eigenem Status. Dieselbe Piste steht bei mehreren Bahnen und kann Abschnitte haben.
 */
object ResortStatusParser {
    /** Weniger Bahnen oder Pisten heißt: Die Seite sieht anders aus als erwartet. */
    const val MINIMUM_LIFTS = 20
    const val MINIMUM_PISTES = 20

    private val reference = Regex("[A-Z]\\d{1,2}")
    private val pisteNumber = Regex("</span>\\s*</span>\\s*([0-9]{1,3}[a-z]?)\\s*<")
    private val hoursPattern = Regex("(\\d{1,2}):(\\d{2})\\s*-\\s*(\\d{1,2}):(\\d{2})")
    private val updatedPattern = Regex("(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4}),?\\s*(\\d{1,2}):(\\d{2})")

    fun parse(html: String, fetched: Time, zone: ZoneId): ResortStatus? {
        val list = html.indexOf("id=\"accordion-facilities\"")
        if (list < 0) return null
        val blocks = html.substring(list).split("class=\"accordion-item facilities-accordion-item\"").drop(1)
        val lifts = HashMap<String, ResortStatus.LiftState>()
        val pistes = HashMap<String, ResortStatus.State>()
        for (block in blocks) {
            val rows = block.split("facilities-accordion-grid--slopes")
            val head = rows.first()
            val isOpen = openState(head) ?: continue
            val ref = text(head, "<span>", "</span>") ?: continue
            if (!reference.matches(ref)) continue
            lifts["lift:$ref"] = ResortStatus.LiftState(isOpen, hours(block))
            for (row in rows.drop(1)) {
                val open = openState(row) ?: continue
                val letter = row.indexOf("status__letter\">")
                if (letter < 0) continue
                val after = row.substring(letter + "status__letter\">".length).take(400)
                val number = pisteNumber.find(after)?.groupValues?.get(1) ?: continue
                val key = "piste:$number"
                val new = if (open) ResortStatus.State.OPEN else ResortStatus.State.CLOSED
                val old = pistes[key]
                pistes[key] = if (old != null && old != new) ResortStatus.State.PARTLY else new
            }
        }
        if (lifts.size < MINIMUM_LIFTS || pistes.size < MINIMUM_PISTES) return null
        return ResortStatus(fetched, updated(html, zone), lifts, pistes)
    }

    private fun openState(s: String): Boolean? {
        val o = s.indexOf("status-icon--open").takeIf { it >= 0 }
        val c = s.indexOf("status-icon--closed").takeIf { it >= 0 }
        return when {
            o == null && c == null -> null
            c == null -> true
            o == null -> false
            else -> o < c
        }
    }

    private fun text(s: String, after: String, until: String): String? {
        val a = s.indexOf(after).takeIf { it >= 0 } ?: return null
        val b = s.indexOf(until, a + after.length).takeIf { it >= 0 } ?: return null
        return s.substring(a + after.length, b).trim()
    }

    /** Reguläre Betriebszeiten („08:30 - 16:00“), nicht die vom Abend. */
    fun hours(block: String): ResortStatus.Hours? {
        val label = block.indexOf("Operating hours").takeIf { it >= 0 } ?: return null
        val m = hoursPattern.find(block.substring(label + "Operating hours".length).take(600)) ?: return null
        val (a, b, c, d) = m.destructured.toList().map { it.toInt() }
        if (a >= 24 || c >= 24 || b >= 60 || d >= 60 || a * 60 + b >= c * 60 + d) return null
        return ResortStatus.Hours(a * 60 + b, c * 60 + d)
    }

    private fun updated(html: String, zone: ZoneId): Time? {
        val label = html.indexOf("Last update").takeIf { it >= 0 } ?: return null
        val m = updatedPattern.find(html.substring(label + "Last update".length).take(80)) ?: return null
        val (d, mo, y, h, mi) = m.destructured
        return ZonedDateTime.of(y.toInt(), mo.toInt(), d.toInt(), h.toInt(), mi.toInt(), 0, 0, zone).toEpochSecond().toDouble()
    }
}

/** Betriebszeiten der Lifte für den Heimweg: vom heutigen Stand, sonst aus dem Paket (`<id>.hours.json`). */
@Serializable
data class LiftHours(
    /** Wann die Zeiten im Paket abgelesen wurden (JJJJ-MM-TT). */
    val asOf: String,
    val source: String,
    /** Je `Lift.groupKey` [öffnet, schließt] in Minuten ab Mitternacht. */
    val lifts: Map<String, List<Int>>,
) {
    fun closing(key: String): Int? = lifts[key]?.takeIf { it.size == 2 }?.get(1)

    /** Zeiten aus einem frischen Stand übernehmen, geschlossene Lifte fallen weg (0). */
    fun updated(status: ResortStatus?): Map<String, Int> {
        val out = lifts.mapNotNull { (k, v) -> if (v.size == 2) k to v[1] else null }.toMap().toMutableMap()
        for ((key, lift) in status?.lifts ?: emptyMap()) {
            if (!lift.isOpen) out[key] = 0 else lift.hours?.let { out[key] = it.closes }
        }
        return out
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        fun parse(text: String): LiftHours = json.decodeFromString(serializer(), text)
    }
}

/** Lawinenstufe laut Lawinenwarndienst Tirol (CAAMLv6, CC BY 4.0), unverändert wiedergegeben (wie iOS). */
@Serializable
data class AvalancheBulletin(
    val region: String,
    val ratings: List<Rating>,
    val validFrom: Time,
    val validUntil: Time,
    val fetched: Time,
) {
    @Serializable
    enum class Level(val value: Int, val title: String) {
        LOW(1, "gering"), MODERATE(2, "mäßig"), CONSIDERABLE(3, "erheblich"), HIGH(4, "groß"), VERY_HIGH(5, "sehr groß");

        companion object {
            fun ofCaaml(s: String): Level? = when (s) {
                "low" -> LOW; "moderate" -> MODERATE; "considerable" -> CONSIDERABLE; "high" -> HIGH; "very_high" -> VERY_HIGH
                else -> null
            }
        }
    }

    /** Eine Stufe für einen Höhenbereich, m; null = nach oben bzw. unten offen. */
    @Serializable
    data class Rating(val level: Level, val above: String? = null, val below: String? = null)

    val highest: Level? get() = ratings.maxOfOrNull { it.level }
    fun isValid(now: Time): Boolean = validFrom <= now && now < validUntil

    /** „Stufe 2 (mäßig) über 2000 m, darunter 1“ */
    val text: String
        get() {
            val top = highest ?: return ""
            val name = "Stufe ${top.value} (${top.title})"
            val main = ratings.firstOrNull { it.level == top }
            if (ratings.map { it.level }.toSet().size <= 1 || main == null) return name
            val other = ratings.filter { it.level != top }.maxOfOrNull { it.level }
            main.above?.let { above ->
                val place = "$name über ${height(above)}"
                return other?.let { "$place, darunter ${it.value}" } ?: place
            }
            main.below?.let { below ->
                val place = "$name unter ${height(below)}"
                return other?.let { "$place, darüber ${it.value}" } ?: place
            }
            return name
        }

    companion object {
        /** Region der Silvretta Arena auf Tiroler Seite. */
        const val REGION_ID = "AT-07-12"
        const val FEED = "https://static.avalanche.report/bulletins/latest/AT-07_de_CAAMLv6.json"
        const val PAGE = "https://lawinen.report"
        const val ATTRIBUTION = "Lawinenwarndienst des Landes Tirol (CC BY 4.0)"

        private fun height(s: String) = if (s == "treeline") "der Waldgrenze" else "$s m"

        fun parse(text: String, region: String = REGION_ID, fetched: Time): AvalancheBulletin? {
            val root = Json.parseToJsonElement(text).jsonObject
            fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
            for (b in root["bulletins"]?.jsonArray ?: return null) {
                val o = b as? JsonObject ?: continue
                val r = (o["regions"] as? JsonArray)?.mapNotNull { it as? JsonObject }?.firstOrNull { it.str("regionID") == region } ?: continue
                val time = o["validTime"] as? JsonObject ?: continue
                val from = time.str("startTime")?.let { runCatching { Instant.parse(it).epochSecond.toDouble() }.getOrNull() } ?: continue
                val until = time.str("endTime")?.let { runCatching { Instant.parse(it).epochSecond.toDouble() }.getOrNull() } ?: continue
                // Vor- und Nachmittag können sich unterscheiden: jede Höhe mit ihrer höchsten Stufe.
                val ratings = ArrayList<Rating>()
                for (d in (o["dangerRatings"] as? JsonArray).orEmpty()) {
                    val dj = d as? JsonObject ?: continue
                    val level = dj.str("mainValue")?.let { Level.ofCaaml(it) } ?: continue
                    val el = dj["elevation"] as? JsonObject
                    val new = Rating(level, el?.str("lowerBound"), el?.str("upperBound"))
                    val i = ratings.indexOfFirst { it.above == new.above && it.below == new.below }
                    if (i >= 0) ratings[i] = ratings[i].copy(level = maxOf(ratings[i].level, level)) else ratings += new
                }
                if (ratings.isEmpty()) continue
                return AvalancheBulletin(r.str("name") ?: region, ratings, from, until, fetched)
            }
            return null
        }
    }
}
