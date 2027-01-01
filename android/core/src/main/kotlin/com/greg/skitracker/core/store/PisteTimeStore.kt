package com.greg.skitracker.core.store

import com.greg.skitracker.core.crew.PisteTime
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.tracking.TrackingMode
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.io.File

/**
 * Deine besten Zeiten je Piste für den Vergleich mit Freunden. Die Trackpunkte eines Tages werden dafür nur einmal gelesen, das Ergebnis
 * liegt je Tag in einer Datei. Sie ist nur ein Zwischenspeicher und steht in keinem Backup.
 */
class PisteTimeStore(private val file: File?) {
    private class Day(val stamp: String, val times: Map<String, PisteTime>)

    private var days: Map<String, Day> = load()
    private val _times = MutableStateFlow(PisteTime.merge(days.values.map { it.times }))
    val times: StateFlow<Map<String, PisteTime>> = _times.asStateFlow()

    /** Rechnet neue und geänderte Tage nach. Langsam, nicht im Hauptthread. Gibt zurück, ob sich eine Bestzeit geändert hat. */
    @Synchronized
    fun refresh(store: DayStore, resort: Resort): Boolean {
        val course by lazy { PisteTime.Course(resort) }
        val new = LinkedHashMap<String, Day>()
        var changed = false
        for (d in store.allDays()) {
            if (d.isActive || d.mode != TrackingMode.SKI || (d.resortID ?: resort.id) != resort.id) continue
            val stamp = "$VERSION|${d.segmentsVersion}|${d.pointCount}|${d.edits}"
            new[d.id] = days[d.id]?.takeIf { it.stamp == stamp } ?: Day(stamp, course.times(store.segments(d), store.points(d))).also { changed = true }
        }
        if (!changed && new.size == days.size) return false
        days = new
        save()
        val best = PisteTime.merge(new.values.map { it.times })
        if (best == _times.value) return false
        _times.value = best
        return true
    }

    private fun load(): Map<String, Day> = runCatching {
        Json.parseToJsonElement(file!!.readText()).jsonObject.mapValues { (_, v) ->
            val o = v.jsonObject
            Day(o["stamp"]!!.jsonPrimitive.content, o["times"]!!.jsonObject.mapNotNull { (k, t) -> PisteTime.fromJson(t)?.let { k to it } }.toMap())
        }
    }.getOrDefault(emptyMap())

    private fun save() {
        val f = file ?: return
        runCatching {
            val text = JsonObject(days.mapValues { (_, d) ->
                buildJsonObject { put("stamp", JsonPrimitive(d.stamp)); put("times", JsonObject(d.times.mapValues { it.value.toJson() })) }
            }).toString()
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(text)
            if (!tmp.renameTo(f)) { f.delete(); tmp.renameTo(f) }
        }
    }

    private companion object {
        /** Erhöhen, wenn sich Messstellen oder Regeln ändern. */
        const val VERSION = 1
    }
}
