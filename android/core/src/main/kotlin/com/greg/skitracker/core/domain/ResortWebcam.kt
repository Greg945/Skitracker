package com.greg.skitracker.core.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Webcam im Skigebiet (`<id>.webcams.json`, Format siehe `docs/formats.md`): nur ein Link, die App lädt selbst kein Bild. */
@Serializable
data class ResortWebcam(val name: String, val elevation: Double? = null, val kind: Kind, val url: String) {
    @Serializable
    enum class Kind { @SerialName("panorama") PANORAMA, @SerialName("live") LIVE, @SerialName("webcam") WEBCAM }

    @Serializable
    data class File(val asOf: String, val source: String, val webcams: List<ResortWebcam>)

    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        /** In der Reihenfolge der Datei (höchste zuerst); Einträge ohne sichere Adresse fehlen. */
        fun parse(text: String): File = json.decodeFromString(File.serializer(), text).let { f -> f.copy(webcams = f.webcams.filter { it.url.startsWith("https://") }) }
    }
}
