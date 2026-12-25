package com.greg.skitracker.core.backup

import com.greg.skitracker.core.crew.RatingBook
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.replay.ReplayParser
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackPointCodec
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Base64

/**
 * Backup aller Skitage, gleiches JSON wie iOS (`BackupFile` in `BackupService.swift`), siehe docs/formats.md.
 * Wichtig für iOS: Daten als ISO 8601 **ohne** Sekundenbruchteile, fehlende Werte weglassen, Schlüssel sortiert.
 */
data class BackupFile(
    val version: Int,
    val exportedAt: Time,
    val appVersion: String,
    val days: List<Day>,
    /** Eigene Pisten-Bewertungen; fehlt in älteren Backups und wenn es keine gibt. */
    val ratings: RatingBook? = null,
) {
    data class Day(
        /** UUID als Text (iOS schreibt Großbuchstaben). */
        val id: String,
        val startDate: Time,
        val endDate: Time?,
        val resortID: String?,
        val note: String?,
        val distance: Double,
        val movingTime: Double,
        val maxSpeed: Double,
        val ascent: Double,
        val descent: Double,
        val maxAltitude: Double?,
        val minAltitude: Double?,
        val pointCount: Int,
        /** `TrackingMode.raw`; fehlt = Skitag. */
        val mode: String?,
        val points: List<TrackPoint>,
        /** Fusionierte Abfahrten ([com.greg.skitracker.core.fusion.FusedRunCodec]); fehlt in älteren Backups. */
        val fusedRuns: List<FusedRun> = emptyList(),
        /** Korrekturen von Hand; fehlt in älteren Backups und bei unveränderten Tagen. */
        val edits: com.greg.skitracker.core.tracking.DayEdits? = null,
    )

    data class FusedRun(val startDate: Time, val endDate: Time, val algorithmVersion: Int, val payload: ByteArray)

    fun encode(): String = buildJsonObject {
        put("appVersion", appVersion)
        put("days", buildJsonArray {
            for (d in days) add(buildJsonObject {
                put("ascent", d.ascent)
                put("descent", d.descent)
                put("distance", d.distance)
                d.edits?.let { put("edits", it.toJson()) }
                d.endDate?.let { put("endDate", iso(it)) }
                if (d.fusedRuns.isNotEmpty()) put("fusedRuns", buildJsonArray {
                    for (f in d.fusedRuns) add(buildJsonObject {
                        put("algorithmVersion", f.algorithmVersion)
                        put("endDate", iso(f.endDate))
                        put("payload", Base64.getEncoder().encodeToString(f.payload))
                        put("startDate", iso(f.startDate))
                    })
                })
                put("id", d.id.uppercase())
                d.maxAltitude?.let { put("maxAltitude", it) }
                put("maxSpeed", d.maxSpeed)
                d.minAltitude?.let { put("minAltitude", it) }
                d.mode?.let { put("mode", it) }
                put("movingTime", d.movingTime)
                d.note?.let { put("note", it) }
                put("pointCount", d.pointCount)
                put("points", Base64.getEncoder().encodeToString(TrackPointCodec.encode(d.points)))
                d.resortID?.let { put("resortID", it) }
                put("startDate", iso(d.startDate))
            })
        })
        put("exportedAt", iso(exportedAt))
        ratings?.takeIf { !it.isEmpty }?.let { put("ratings", it.toJson()) }
        put("version", version)
    }.toString()

    companion object {
        const val CURRENT_VERSION = 1

        fun decode(text: String): BackupFile {
            val o = Json.parseToJsonElement(text).jsonObject
            val version = o.int("version") ?: error("Kein Backup")
            require(version <= CURRENT_VERSION) { "Backup-Version $version wird nicht unterstützt." }
            val days = o["days"]!!.jsonArray.map { e ->
                val d = e.jsonObject
                Day(
                    id = d.str("id")!!,
                    startDate = ReplayParser.parseIso(d.str("startDate")!!),
                    endDate = d.str("endDate")?.let { ReplayParser.parseIso(it) },
                    resortID = d.str("resortID"),
                    note = d.str("note"),
                    distance = d.dbl("distance") ?: 0.0,
                    movingTime = d.dbl("movingTime") ?: 0.0,
                    maxSpeed = d.dbl("maxSpeed") ?: 0.0,
                    ascent = d.dbl("ascent") ?: 0.0,
                    descent = d.dbl("descent") ?: 0.0,
                    maxAltitude = d.dbl("maxAltitude"),
                    minAltitude = d.dbl("minAltitude"),
                    pointCount = d.int("pointCount") ?: 0,
                    mode = d.str("mode"),
                    points = TrackPointCodec.decode(Base64.getDecoder().decode(d.str("points") ?: "")),
                    fusedRuns = (d["fusedRuns"] as? kotlinx.serialization.json.JsonArray)?.mapNotNull { fe ->
                        val f = fe as? JsonObject ?: return@mapNotNull null
                        FusedRun(
                            startDate = ReplayParser.parseIso(f.str("startDate") ?: return@mapNotNull null),
                            endDate = ReplayParser.parseIso(f.str("endDate") ?: return@mapNotNull null),
                            algorithmVersion = f.int("algorithmVersion") ?: 0,
                            payload = Base64.getDecoder().decode(f.str("payload") ?: ""),
                        )
                    } ?: emptyList(),
                    edits = (d["edits"] as? JsonObject)?.let { com.greg.skitracker.core.tracking.DayEdits.fromJson(it) },
                )
            }
            return BackupFile(
                version = version,
                exportedAt = o.str("exportedAt")?.let { ReplayParser.parseIso(it) } ?: 0.0,
                appVersion = o.str("appVersion") ?: "",
                days = days,
                ratings = o["ratings"]?.let { RatingBook.fromJson(it) },
            )
        }

        /** ISO 8601 in ganzen Sekunden, wie Swifts `.iso8601`. */
        fun iso(t: Time): String = DateTimeFormatter.ISO_INSTANT.format(Instant.ofEpochSecond(Math.floor(t).toLong()))

        private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
        private fun JsonObject.dbl(k: String) = (this[k] as? JsonPrimitive)?.doubleOrNull
        private fun JsonObject.int(k: String) = (this[k] as? JsonPrimitive)?.intOrNull
    }
}
