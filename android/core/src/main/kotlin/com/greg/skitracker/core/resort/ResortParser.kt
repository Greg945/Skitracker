package com.greg.skitracker.core.resort

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.PisteDifficulty
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortManifest
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.PlanGeoreference
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Liest Skigebiets-Pakete (`<id>.resort.json`, `<id>.runs.geojson`, `<id>.lifts.geojson`).
 * Woher die Dateien kommen (Assets, Dateien), entscheidet der Aufrufer. Gegenstück zu `ResortLoader.swift`.
 */
object ResortParser {
    val json = Json { ignoreUnknownKeys = true }

    fun manifest(text: String): ResortManifest = json.decodeFromString(ResortManifest.serializer(), text)

    fun parse(manifestJson: String, runsGeoJson: String, liftsGeoJson: String): Resort {
        val manifest = manifest(manifestJson)
        val pistes = features(runsGeoJson).mapNotNull { (line, p) ->
            if (line.size < 2) return@mapNotNull null
            Piste(
                id = p.str("id") ?: return@mapNotNull null,
                ref = p.str("ref"), name = p.str("name"),
                difficulty = PisteDifficulty.fromOsm(p.str("difficulty")),
                isArea = p.bool("area") ?: false, isConnection = p.bool("connection") ?: false,
                line = line, length = p.dbl("length") ?: GeoMath.length(line),
                minElevation = p.dbl("minEle"), maxElevation = p.dbl("maxEle"),
                elevations = (p["__elevations"] as? JsonArray)?.map { it.jsonPrimitive.doubleOrNull ?: 0.0 },
            )
        }
        val lifts = features(liftsGeoJson).mapNotNull { (line, p) ->
            if (line.size < 2) return@mapNotNull null
            Lift(
                id = p.str("id") ?: return@mapNotNull null,
                ref = p.str("ref"), name = p.str("name"), kind = LiftKind.fromOsm(p.str("liftType")),
                line = line, length = p.dbl("length") ?: GeoMath.length(line),
                bottomElevation = p.dbl("bottomEle"), topElevation = p.dbl("topEle"),
                duration = p.dbl("duration"), capacity = p.dbl("capacity"),
                heated = p.bool("heating"), bubble = p.bool("bubble"),
            )
        }
        return Resort(manifest, pistes, lifts)
    }

    fun planGeoreference(text: String): PlanGeoreference? =
        runCatching { json.decodeFromString(PlanGeoreference.serializer(), text) }.getOrNull()

    /** (Hauptlinie, Eigenschaften) je Feature. Polygone: Außenring. */
    private fun features(text: String): List<Pair<List<GeoPoint>, JsonObject>> {
        val root = json.parseToJsonElement(text).jsonObject
        return root["features"]!!.jsonArray.map { f ->
            val o = f.jsonObject
            val geometry = o["geometry"] as? JsonObject
            val props = o["properties"] as? JsonObject ?: JsonObject(emptyMap())
            val coords = geometry?.get("coordinates")
            var props2 = props
            val line = when ((geometry?.get("type") as? JsonPrimitive)?.content) {
                "LineString" -> {
                    // Höhe je Punkt (dritte Koordinate), wenn alle Punkte eine haben
                    val raw = coords as JsonArray
                    if (raw.isNotEmpty() && raw.all { it.jsonArray.size > 2 }) {
                        props2 = JsonObject(props + ("__elevations" to JsonArray(raw.map { it.jsonArray[2] })))
                    }
                    points(raw)
                }
                "Polygon" -> (coords as JsonArray).firstOrNull()?.let { points(it.jsonArray) } ?: emptyList()
                else -> emptyList()
            }
            line to props2
        }
    }

    private fun points(arr: JsonArray): List<GeoPoint> = arr.map {
        val c = it.jsonArray
        GeoPoint(latitude = c[1].jsonPrimitive.doubleOrNull ?: 0.0, longitude = c[0].jsonPrimitive.doubleOrNull ?: 0.0)
    }

    private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
        ?: (this[k] as? JsonPrimitive)?.takeIf { !it.isString && it.content != "null" }?.content
    private fun JsonObject.dbl(k: String) = (this[k] as? JsonPrimitive)?.doubleOrNull
    private fun JsonObject.bool(k: String) = (this[k] as? JsonPrimitive)?.booleanOrNull
}
