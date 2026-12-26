package com.greg.skitracker.core.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Ort am Berg, zu dem man mit Ski hinfährt: Hütte, WC oder Pistenrettung (`<id>.pois.json`, aus OpenStreetMap). */
@Serializable
data class ResortPlace(
    val id: String,
    val kind: Kind,
    val name: String? = null,
    val lat: Double,
    val lon: Double,
) {
    @Serializable
    enum class Kind { @SerialName("hut") HUT, @SerialName("toilet") TOILET, @SerialName("rescue") RESCUE }

    val point: GeoPoint get() = GeoPoint(lat, lon)
    /** Schlüssel beim Antippen auf der Karte, neben „piste:12“ und „lift:A1“. */
    val key: String get() = KEY_PREFIX + id
    val title: String
        get() = name ?: when (kind) {
            Kind.HUT -> "Hütte"
            Kind.TOILET -> "WC"
            Kind.RESCUE -> "Pistenrettung"
        }

    @Serializable
    data class File(val asOf: String, val source: String? = null, val places: List<ResortPlace>)

    companion object {
        const val KEY_PREFIX = "place:"
        private val json = Json { ignoreUnknownKeys = true }
        fun parse(text: String): File = json.decodeFromString(File.serializer(), text)
    }
}
