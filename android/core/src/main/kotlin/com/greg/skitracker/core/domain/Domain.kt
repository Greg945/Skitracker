package com.greg.skitracker.core.domain

import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.geo.GeoMath
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Zeit in der ganzen Core-Schicht: Sekunden seit 1.1.1970 UTC (Double), wie `Date.timeIntervalSince1970`.
 * Bewusst kein Framework-Typ, damit alles deterministisch und ohne Android testbar bleibt.
 */
typealias Time = Double

/** Sekunden zwischen 1.1.1970 und dem Apple-Referenzdatum 1.1.2001 (für Dateiformate von iOS). */
const val APPLE_REFERENCE_OFFSET = 978_307_200.0

/** Ein Punkt auf der Erde (WGS84). Gegenstück zu `Core/Domain/GeoPoint.swift`. */
@Serializable
data class GeoPoint(
    val latitude: Double,
    val longitude: Double,
) {
    val isValid: Boolean
        get() = latitude in -90.0..90.0 && longitude in -180.0..180.0 && !(latitude == 0.0 && longitude == 0.0)
}

/**
 * Pistenschwierigkeit, Werte wie OSM `piste:difficulty`.
 * In Österreich: easy = blau, intermediate = rot, advanced/expert = schwarz, freeride = Skiroute.
 */
@Serializable
enum class PisteDifficulty(val raw: String) {
    @SerialName("novice") NOVICE("novice"),
    @SerialName("easy") EASY("easy"),
    @SerialName("intermediate") INTERMEDIATE("intermediate"),
    @SerialName("advanced") ADVANCED("advanced"),
    @SerialName("expert") EXPERT("expert"),
    @SerialName("freeride") FREERIDE("freeride"),
    @SerialName("extreme") EXTREME("extreme"),
    @SerialName("unknown") UNKNOWN("unknown");

    val title: String
        get() = when (this) {
            NOVICE, EASY -> "leicht (blau)"
            INTERMEDIATE -> "mittel (rot)"
            ADVANCED, EXPERT -> "schwer (schwarz)"
            FREERIDE, EXTREME -> "Skiroute"
            UNKNOWN -> "unbekannt"
        }

    companion object {
        fun fromOsm(value: String?): PisteDifficulty = entries.firstOrNull { it.raw == value } ?: UNKNOWN
    }
}

/** Lifttyp, Werte wie OSM `aerialway=*`. */
@Serializable
enum class LiftKind(val raw: String) {
    @SerialName("cable_car") CABLE_CAR("cable_car"),
    @SerialName("gondola") GONDOLA("gondola"),
    @SerialName("mixed_lift") MIXED_LIFT("mixed_lift"),
    @SerialName("chair_lift") CHAIR_LIFT("chair_lift"),
    @SerialName("drag_lift") DRAG_LIFT("drag_lift"),
    @SerialName("t-bar") T_BAR("t-bar"),
    @SerialName("j-bar") J_BAR("j-bar"),
    @SerialName("platter") PLATTER("platter"),
    @SerialName("rope_tow") ROPE_TOW("rope_tow"),
    @SerialName("magic_carpet") MAGIC_CARPET("magic_carpet"),
    @SerialName("other") OTHER("other");

    val title: String
        get() = when (this) {
            CABLE_CAR -> "Pendelbahn"
            GONDOLA -> "Gondelbahn"
            MIXED_LIFT -> "Kombibahn"
            CHAIR_LIFT -> "Sessellift"
            DRAG_LIFT, T_BAR, J_BAR, PLATTER -> "Schlepplift"
            ROPE_TOW -> "Seillift"
            MAGIC_CARPET -> "Förderband"
            OTHER -> "Lift"
        }

    companion object {
        fun fromOsm(value: String?): LiftKind = entries.firstOrNull { it.raw == value } ?: OTHER
    }
}

/** Art eines Abschnitts im Skitag. Steht in Replays auch als Sollwert („truth“). */
@Serializable
enum class SegmentKind(val raw: String) {
    @SerialName("run") RUN("run"),
    @SerialName("lift") LIFT("lift"),
    @SerialName("pause") PAUSE("pause"),
    @SerialName("queue") QUEUE("queue"),
    @SerialName("walk") WALK("walk"),
    @SerialName("other") OTHER("other");

    companion object {
        fun fromRaw(value: String?): SegmentKind? = entries.firstOrNull { it.raw == value }
    }
}

/** Kopfdaten eines Skigebiets-Pakets (`<id>.resort.json`). */
@Serializable
data class ResortManifest(
    val id: String,
    val name: String,
    /** [Länge, Breite] */
    val center: List<Double>,
    val zoom: Double,
    /** [minLon, minLat, maxLon, maxLat] */
    val bbox: List<Double>,
    val generated: String? = null,
    val attribution: String,
    /** Teilgebiete (z. B. Samnaun) für Abzeichen. */
    val regions: List<Region>? = null,
    /** Pistenrettung des Skigebiets; fehlt in älteren Paketen. */
    val emergency: List<com.greg.skitracker.core.safety.EmergencyContact>? = null,
) {
    @Serializable
    data class Region(
        val id: String,
        val name: String,
        /** Lifte, deren Nummer so beginnt, gehören zum Teilgebiet. */
        val liftRefPrefixes: List<String>,
    ) {
        fun contains(lift: Lift): Boolean {
            val first = lift.ref?.firstOrNull() ?: return false
            return liftRefPrefixes.contains(first.toString())
        }
    }

    fun contains(p: GeoPoint): Boolean =
        bbox.size == 4 && p.longitude in bbox[0]..bbox[2] && p.latitude in bbox[1]..bbox[3]
}

/** Eine Piste (ein OSM-Weg). Mehrere Wege mit gleicher Nummer bilden eine Piste, siehe [groupKey]. */
data class Piste(
    val id: String,
    val ref: String?,
    val name: String?,
    val difficulty: PisteDifficulty,
    val isArea: Boolean,
    val isConnection: Boolean,
    /** Linie bzw. Außenring der Fläche. */
    val line: List<GeoPoint>,
    val length: Double,
    val minElevation: Double?,
    val maxElevation: Double?,
    /** Höhe je Punkt von [line] (aus dem Paket), für Richtung bergab und Navigation. */
    val elevations: List<Double>? = null,
) {
    /** Gruppiert Wege zu „einer Piste“: Nummer, sonst Name, sonst der Weg selbst. */
    val groupKey: String
        get() = when {
            !ref.isNullOrEmpty() -> "piste:$ref"
            !name.isNullOrEmpty() -> "piste:$name"
            else -> "piste:$id"
        }

    /** „12 Idjochabfahrt“, „Piste 12“, „Skiweg“ … */
    val title: String
        get() = when {
            !ref.isNullOrEmpty() && !name.isNullOrEmpty() && name != ref && !name.startsWith("Piste") -> "$ref $name"
            !ref.isNullOrEmpty() -> "Piste $ref"
            !name.isNullOrEmpty() -> name
            else -> if (isConnection) "Skiweg" else "Piste ohne Namen"
        }
}

data class Lift(
    val id: String,
    val ref: String?,
    val name: String?,
    val kind: LiftKind,
    /** Von der Tal- zur Bergstation. */
    val line: List<GeoPoint>,
    val length: Double,
    val bottomElevation: Double?,
    val topElevation: Double?,
    /** Fahrzeit laut OSM, s. */
    val duration: Double?,
    /** Personen pro Stunde. */
    val capacity: Double?,
    val heated: Boolean?,
    val bubble: Boolean?,
) {
    /** Sektionen einer Bahn (gleiche Nummer) zählen als eine Bahn. */
    val groupKey: String get() = "lift:${if (!ref.isNullOrEmpty()) ref else id}"

    val title: String
        get() = when {
            !ref.isNullOrEmpty() && name != null -> "$ref $name"
            name != null -> name
            else -> kind.title
        }
}

/** Ein Skigebiet mit allen Pisten und Liften. */
class Resort(
    val manifest: ResortManifest,
    val pistes: List<Piste>,
    val lifts: List<Lift>,
) {
    val id: String get() = manifest.id

    fun piste(id: String): Piste? = pistes.firstOrNull { it.id == id }
    fun lift(id: String): Lift? = lifts.firstOrNull { it.id == id }

    /** Ein Weg der Piste mit dieser Gruppe (für Farbe/Schwierigkeit): der längste. */
    fun pisteForGroup(key: String): Piste? =
        pistes.filter { it.groupKey == key && !it.isArea }.maxByOrNull { it.length }

    fun liftForGroup(key: String): Lift? = lifts.firstOrNull { it.groupKey == key }

    /** Titel einer Gruppe (Piste oder Lift) für Statistiken. */
    fun titleForGroup(key: String): String {
        pistes.firstOrNull { it.groupKey == key && !it.isArea }?.let { return it.title }
        val l = lifts.firstOrNull { it.groupKey == key } ?: return "Unbekannt"
        val sections = lifts.filter { it.groupKey == key }
        if (sections.size > 1 && l.name != null) {
            // Bei mehreren Sektionen den gemeinsamen Namen ohne „I/II“ zeigen.
            val base = l.name.replace(Regex("""\s+(I{1,3}|IV|\d)$"""), "")
            return listOfNotNull(l.ref, base).joinToString(" ")
        }
        return l.title
    }

    /**
     * Eckdaten der längsten durchgehenden Abfahrt, nicht die Summe aller Varianten. [profile]: das längste aus [PisteProfile.all];
     * ohne Profil (oder solange es noch rechnet) zählt der längste einzelne Weg.
     */
    fun factsForPisteGroup(key: String, profile: PisteProfile? = null): ElementFacts {
        val ways = pistes.filter { it.groupKey == key }
        val lines = ways.filter { !it.isArea }
        val longest = lines.maxByOrNull { it.length }
        val heights = longest?.let { listOf(it) } ?: ways   // nur Flächen: deren Höhen, ohne Länge
        return ElementFacts(
            sections = maxOf(lines.size, if (ways.isEmpty()) 0 else 1),
            length = profile?.length ?: longest?.length ?: 0.0,
            top = profile?.top ?: heights.mapNotNull { it.maxElevation }.maxOrNull(),
            bottom = profile?.bottom ?: heights.mapNotNull { it.minElevation }.minOrNull(),
        )
    }

    fun factsForLiftGroup(key: String): ElementFacts {
        val sections = lifts.filter { it.groupKey == key }
        val durations = sections.mapNotNull { it.duration }
        return ElementFacts(
            sections = sections.size,
            length = sections.sumOf { it.length },
            top = sections.mapNotNull { it.topElevation }.maxOrNull(),
            bottom = sections.mapNotNull { it.bottomElevation }.minOrNull(),
            duration = if (durations.size == sections.size && durations.isNotEmpty()) durations.sum() else null,
            capacity = sections.mapNotNull { it.capacity }.minOrNull(),
        )
    }

    companion object {
        fun lengthOf(line: List<GeoPoint>): Double = GeoMath.length(line)
    }
}

/** Daten einer ganzen Piste bzw. Bahn (alle OSM-Wege mit demselben `groupKey`). */
data class ElementFacts(
    /** Anzahl der Teilstücke bzw. Sektionen. */
    val sections: Int,
    /** Lifte: alle Sektionen zusammen. Pisten: längste durchgehende Abfahrt (Pistenflächen zählen nicht mit), m. */
    val length: Double,
    val top: Double?,
    val bottom: Double?,
    /** Fahrzeit laut Daten (nur Lifte, nur wenn alle Sektionen eine haben), s. */
    val duration: Double? = null,
    /** Personen pro Stunde (kleinste Sektion begrenzt, nur Lifte). */
    val capacity: Double? = null,
) {
    val drop: Double? get() = if (top != null && bottom != null) top - bottom else null

    /** Durchschnittliches Gefälle bzw. Steigung in Prozent. */
    val gradient: Double? get() = drop?.let { if (length > 0) it / length * 100 else null }

    /** Lifte: Durchschnittsgeschwindigkeit, m/s. */
    val speed: Double? get() = if (duration != null && duration > 0 && length > 0) length / duration else null

    /** Geschätzte Fahrzeit für die ganze Piste bei [TYPICAL_RUN_SPEED], s. */
    val estimatedRunTime: Double? get() = if (length > 0) length / TYPICAL_RUN_SPEED else null

    companion object {
        /** Typisches Tempo eines Durchschnitts-Skifahrers auf der Piste (inkl. Schwüngen), m/s. */
        const val TYPICAL_RUN_SPEED = 25 / 3.6
    }
}
