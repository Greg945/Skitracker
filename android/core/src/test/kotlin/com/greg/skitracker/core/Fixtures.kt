package com.greg.skitracker.core

import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.TerrainTiles
import com.greg.skitracker.core.replay.ReplayLog
import com.greg.skitracker.core.replay.ReplayParser
import com.greg.skitracker.core.resort.ResortParser
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingEngine
import java.io.File
import javax.imageio.ImageIO

/** Gemeinsame Test-Daten aus der iOS-App (Replays, Ischgl-Paket). */
object Fixtures {
    val replays = listOf("ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay", "ischgl_real_day.skireplay")

    private val replayDir = File(System.getProperty("replayDir") ?: "../../ios/Skitracker/Resources/Replays")
    private val resortDir = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts")
    private val cache = mutableMapOf<String, ReplayLog>()

    fun replay(name: String): ReplayLog = cache.getOrPut(name) {
        var log = ReplayParser.parse(File(replayDir, name).readText())
        val imu = File(replayDir, log.header.imuFile ?: name.removeSuffix(".skireplay") + ".skimotion")
        if (imu.exists()) log = ReplayParser.attachImu(imu.readBytes(), log)
        log
    }

    fun file(name: String): File = File(replayDir, name)

    val ischgl: Resort by lazy {
        val dir = File(resortDir, "ischgl")
        ResortParser.parse(
            File(dir, "ischgl.resort.json").readText(),
            File(dir, "ischgl.runs.geojson").readText(),
            File(dir, "ischgl.lifts.geojson").readText(),
        )
    }

    /** Das mitgelieferte Geländemodell. */
    val terrain: TerrainTiles by lazy {
        TerrainTiles(File(resortDir, "ischgl/ischgl.terrain.pmtiles").readBytes()) { bytes ->
            ImageIO.read(bytes.inputStream())?.let { img ->
                TerrainTiles.Image(img.width, img.height, img.getRGB(0, 0, img.width, img.height, null, 0, img.width))
            }
        }
    }

    /** Spielt ein Replay durch die Engine und gibt Engine und Punkte zurück. */
    fun track(name: String): Pair<TrackingEngine, List<TrackPoint>> {
        val engine = TrackingEngine()
        for (e in replay(name).entries) engine.process(e.event)
        return engine to engine.drainPoints()
    }
}
