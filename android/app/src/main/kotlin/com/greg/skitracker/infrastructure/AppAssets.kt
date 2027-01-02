package com.greg.skitracker.infrastructure

import android.content.Context
import com.greg.skitracker.core.domain.PisteVideoCatalog
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.PlanGeoreference
import com.greg.skitracker.core.map.MapStyle
import com.greg.skitracker.core.replay.RawSensorRecorder
import com.greg.skitracker.core.replay.ReplayLog
import com.greg.skitracker.core.replay.ReplayParser
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.resort.ResortParser
import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Mitgelieferte Daten aus `ios/Skitracker/Resources` (als Assets eingebunden): Skigebiets-Pakete,
 * Karten und Replays. Gegenstück zu `ResortLoader`, `MapStyle.prepare` und `ReplayCatalog` auf iOS.
 */
class AppAssets(private val context: Context) {
    private val assets = context.assets

    /** IDs aller mitgelieferten Skigebiete (Ordner unter `Resorts/`). */
    fun resortIDs(): List<String> = (assets.list("Resorts") ?: emptyArray()).sorted()

    private fun text(path: String) = assets.open(path).bufferedReader().use { it.readText() }

    fun loadResort(id: String): Resort = ResortParser.parse(
        text("Resorts/$id/$id.resort.json"),
        text("Resorts/$id/$id.runs.geojson"),
        text("Resorts/$id/$id.lifts.geojson"),
    )

    fun planGeoreference(id: String): PlanGeoreference? =
        runCatching { ResortParser.planGeoreference(text("Resorts/$id/$id.pistenplan.json")) }.getOrNull()

    /** Pisten-Videos (`<id>.videos.json`), null wenn das Paket keine hat. */
    fun videos(id: String): PisteVideoCatalog? = runCatching { PisteVideoCatalog.parse(text("Resorts/$id/$id.videos.json")) }.getOrNull()

    /** Übliche Betriebszeiten der Lifte (`<id>.hours.json`). */
    fun liftHours(id: String): com.greg.skitracker.core.status.LiftHours? =
        runCatching { com.greg.skitracker.core.status.LiftHours.parse(text("Resorts/$id/$id.hours.json")) }.getOrNull()

    /** Hütten, WCs, Pistenrettung (`<id>.pois.json`). */
    fun places(id: String): List<com.greg.skitracker.core.domain.ResortPlace> =
        runCatching { com.greg.skitracker.core.domain.ResortPlace.parse(text("Resorts/$id/$id.pois.json")).places }.getOrDefault(emptyList())

    /** Speisekarten und Infos zu den Hütten (`<id>.restaurants.json`). */
    fun restaurants(id: String): List<com.greg.skitracker.core.domain.ResortRestaurant> =
        runCatching { com.greg.skitracker.core.domain.ResortRestaurant.parse(text("Resorts/$id/$id.restaurants.json")).restaurants }.getOrDefault(emptyList())

    /** Busplan im Tal (`<id>.bus.json`), null wenn das Paket keinen hat. */
    fun bus(id: String): com.greg.skitracker.core.domain.BusPlan? =
        runCatching { com.greg.skitracker.core.domain.BusPlan.parse(text("Resorts/$id/$id.bus.json")) }.getOrNull()

    /** Webcams (`<id>.webcams.json`), null wenn das Paket keine hat. */
    fun webcams(id: String): com.greg.skitracker.core.domain.ResortWebcam.File? =
        runCatching { com.greg.skitracker.core.domain.ResortWebcam.parse(text("Resorts/$id/$id.webcams.json")) }.getOrNull()

    /** Pistenplan-Bild als Datei (wird beim ersten Mal aus den Assets kopiert). */
    fun pistePlanImage(id: String): File? = runCatching { copy("Resorts/$id/$id.pistenplan.jpg") }.getOrNull()

    /** Höhenmodell eines Skigebiets (PMTiles, rund 10 MB) als Bytes, null = keins. */
    fun terrainData(id: String): ByteArray? =
        runCatching { assets.open("Resorts/$id/$id.terrain.pmtiles").use { it.readBytes() } }.getOrNull()

    // Karte

    private val mapDir = File(context.filesDir, "MapAssets")

    /** Kopiert eine Asset-Datei einmalig in den App-Speicher (MapLibre liest PMTiles nur von Dateien). */
    @Synchronized   // Zwei Karten beim ersten Start schrieben sonst in dieselbe Datei, und sie bliebe kaputt.
    private fun copy(assetPath: String, target: File = File(mapDir, assetPath.substringAfterLast('/'))): File {
        if (target.exists() && target.length() > 0) return target
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, target.name + ".tmp")
        assets.open(assetPath).use { input -> tmp.outputStream().use { input.copyTo(it) } }
        tmp.renameTo(target)
        return target
    }

    private fun copyIfPresent(assetPath: String): File? = runCatching { copy(assetPath) }.getOrNull()

    /**
     * Schreibt Glyphen und Karten in den App-Speicher und baut den Stil (JSON). Langsam beim ersten Mal
     * (rund 30 MB kopieren), deshalb nicht im Hauptthread aufrufen.
     */
    fun mapStyle(resort: Resort?, online: Boolean): String {
        val glyphDir = File(mapDir, "glyphs")
        for (name in assets.list("Map") ?: emptyArray()) {
            if (!name.endsWith(".pbf")) continue
            val parts = name.removeSuffix(".pbf").split("~")
            if (parts.size != 3 || parts[0] != "glyph") continue
            copy("Map/$name", File(File(glyphDir, parts[1]), "${parts[2]}.pbf"))
        }
        fun url(f: File?) = f?.let { "file://" + it.absolutePath }
        val id = resort?.id
        return MapStyle.build(
            resort = resort,
            resortBasemap = url(id?.let { copyIfPresent("Resorts/$it/$it.basemap.pmtiles") }),
            world = url(copyIfPresent("Map/world.basemap.pmtiles")),
            alps = url(copyIfPresent("Map/alps.basemap.pmtiles")),
            hillshade = id?.let(::hillshade),
            glyphs = "file://" + glyphDir.absolutePath,
            online = online,
        )
    }

    private fun hillshade(id: String): MapStyle.Hillshade? = runCatching {
        // Bis 5.09 lag hier das Höhenmodell für die Karte, 4 MB, die niemand mehr liest.
        File(mapDir, "$id.terrain.pmtiles").delete()
        val corners = Json.parseToJsonElement(text("Resorts/$id/$id.hillshade.json")).jsonObject.getValue("coordinates").jsonArray
            .map { c -> c.jsonArray.map { it.jsonPrimitive.double } }
        MapStyle.Hillshade("file://" + copy("Resorts/$id/$id.hillshade.webp").absolutePath, corners)
    }.getOrNull()

    // Replays

    /** Eigene Replays (Rohdaten-Aufzeichnungen) liegen hier. */
    val replayDirectory: File get() = File(context.filesDir, "Replays").also { it.mkdirs() }

    data class ReplayItem(val name: String, val assetPath: String?, val file: File?) {
        val displayName: String get() = name.removeSuffix(".${RawSensorRecorder.FILE_EXTENSION}").replace('_', ' ')
        val isBundled: Boolean get() = assetPath != null
    }

    fun replays(): List<ReplayItem> {
        val ext = ".${RawSensorRecorder.FILE_EXTENSION}"
        val bundled = (assets.list("Replays") ?: emptyArray()).filter { it.endsWith(ext) }
            .map { ReplayItem(it, "Replays/$it", null) }
        val own = (replayDirectory.listFiles() ?: emptyArray()).filter { it.name.endsWith(ext) }
            .map { ReplayItem(it.name, null, it) }
        return (bundled + own).sortedBy { it.displayName }
    }

    fun loadReplay(item: ReplayItem): ReplayLog {
        val text = item.assetPath?.let { text(it) } ?: item.file!!.readText()
        val log = ReplayParser.parse(text)
        // Bewegungs-Rohdaten (.skimotion) liegen neben dem Replay
        val imuName = log.header.imuFile ?: (item.name.substringBeforeLast('.') + "." + ImuFileCodec.FILE_EXTENSION)
        val imu = if (item.assetPath != null) runCatching { assets.open("Replays/$imuName").use { it.readBytes() } }.getOrNull()
        else File(item.file!!.parentFile, imuName).takeIf { it.exists() }?.readBytes()
        return imu?.let { runCatching { ReplayParser.attachImu(it, log) }.getOrNull() } ?: log
    }
}
