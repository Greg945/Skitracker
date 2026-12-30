package com.greg.skitracker.core.safety

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.matching.SpatialIndex
import kotlinx.serialization.Serializable
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/** Eine Notrufnummer (wie `EmergencyContact` auf iOS). Die des Skigebiets stehen im Paket (`emergency` im Manifest). */
@Serializable
data class EmergencyContact(
    val title: String,
    val number: String,
    /** Teilgebiet, für das sie zuständig ist (`ResortManifest.Region.id`); null = Hauptgebiet. */
    val region: String? = null,
) {
    /** Für `tel:`: nur Ziffern und Plus. */
    val dial: String get() = number.filter { it.isDigit() || it == '+' }

    companion object {
        /** Gilt überall in den Alpen bzw. je Land. */
        val general = listOf(
            EmergencyContact("Euronotruf", "112"),
            EmergencyContact("Bergrettung Österreich", "140"),
            EmergencyContact("Rega Schweiz", "1414", "samnaun"),
        )
    }
}

/**
 * Beschreibt eine Stelle so, wie man sie am Telefon durchgibt (wie `EmergencyLocator.swift`): Piste, Abstand zur
 * nächsten Liftstation, Höhe, Koordinaten. Rechnet nur mit dem Skigebiets-Paket, geht also ohne Netz.
 */
class EmergencyLocator(resort: Resort) {
    data class Place(
        /** „Auf Piste 12“ oder „80 m neben Piste 12“; null = keine Piste in der Nähe. */
        val piste: String? = null,
        /** „250 m nordöstlich der Bergstation B3 Idjochbahn“; null = weit weg vom Skigebiet. */
        val station: String? = null,
        /** Teilgebiet des nächsten Lifts (null = Hauptgebiet). */
        val region: String? = null,
    ) {
        /** Kurz für das Band: „Piste 12“, „80 m neben Piste 12“ oder die Station. Im Lift nur die Station. */
        fun short(inLift: Boolean = false): String? = if (inLift) station else piste?.removePrefix("Auf ") ?: station
    }

    private class Station(val point: GeoPoint, val title: String, val region: String?)

    private val pistes: List<Piste> = resort.pistes.filter { !it.isArea && it.line.size >= 2 }
    private val index = SpatialIndex(pistes.map { it.line }, 100.0)
    private val contacts: List<EmergencyContact> = resort.manifest.emergency ?: emptyList()
    private val stations: List<Station> = resort.lifts.filter { it.line.size >= 2 }.flatMap { lift ->
        val region = resort.manifest.regions?.firstOrNull { it.contains(lift) }?.id
        listOf(Station(lift.line.first(), "Talstation ${lift.title}", region), Station(lift.line.last(), "Bergstation ${lift.title}", region))
    }

    fun place(p: GeoPoint): Place {
        var piste: String? = null
        // Am Telefon hilft eine Nummer mehr als ein Weg ohne Namen, der ein paar Meter näher liegt.
        val named = index.query(p, NEAR_PISTE).filter { !pistes[it.line].ref.isNullOrEmpty() || !pistes[it.line].name.isNullOrEmpty() }
        named.minByOrNull { it.distance }?.let { hit ->
            val title = pistes[hit.line].title
            val name = if (title.startsWith("Piste")) title else "Piste $title"
            piste = if (hit.distance <= ON_PISTE) "Auf $name" else "${rounded(hit.distance)} m neben $name"
        }
        val nearest = stations.map { it to GeoMath.distance(it.point, p) }.minByOrNull { it.second }
        if (nearest == null || nearest.second > NEAR_STATION) return Place(piste)
        val (station, distance) = nearest
        val text = if (distance < 30) "Bei der ${station.title}"
        else "${rounded(distance)} m ${direction(GeoMath.bearing(station.point, p))} der ${station.title}"
        return Place(piste, text, station.region)
    }

    /** Zuständige Pistenrettung zuerst, danach die allgemeinen Nummern des Landes. */
    fun contacts(place: Place?): List<EmergencyContact> = sorted(contacts, place?.region) + sorted(EmergencyContact.general, place?.region)

    companion object {
        /** Bis hier gilt man als auf der Piste (Abstand zur Mittellinie), bis [NEAR_PISTE] als daneben, m. */
        const val ON_PISTE = 40.0
        const val NEAR_PISTE = 300.0
        const val NEAR_STATION = 3000.0

        private fun sorted(list: List<EmergencyContact>, region: String?): List<EmergencyContact> {
            // 112 geht in jedem Netz und bleibt vorn.
            fun rank(c: EmergencyContact) = if (c.number == "112") 0 else if (c.region == region) 1 else 2
            return list.withIndex().sortedWith(compareBy({ rank(it.value) }, { it.index })).map { it.value }
        }

        private fun rounded(m: Double) = max(10, (m / 10).roundToInt() * 10)

        fun direction(bearing: Double): String {
            val names = listOf("nördlich", "nordöstlich", "östlich", "südöstlich", "südlich", "südwestlich", "westlich", "nordwestlich")
            return names[((bearing / 45).roundToInt() % 8 + 8) % 8]
        }

        /** „46.98065, 10.31652“, mit Punkt, damit man es überall eingeben kann. */
        fun decimal(p: GeoPoint) = String.format(Locale.US, "%.5f, %.5f", p.latitude, p.longitude)

        /** Grad, Minuten, Sekunden: so fragen Leitstellen und Hubschrauber oft danach. */
        fun degrees(p: GeoPoint): String {
            fun text(v: Double, positive: String, negative: String): String {
                val tenths = Math.round(abs(v) * 36_000).toInt()
                val d = tenths / 36_000
                val m = tenths % 36_000 / 600
                val s = (tenths % 600) / 10.0
                return String.format(Locale.GERMANY, "%d° %02d′ %04.1f″ ", d, m, s) + if (v >= 0) positive else negative
            }
            return text(p.latitude, "N", "S") + ", " + text(p.longitude, "O", "W")
        }

        /** Fertige Nachricht zum Verschicken. */
        fun message(p: GeoPoint, place: Place?, altitude: Double?, accuracy: Double?, time: String): String {
            val link = String.format(Locale.US, "https://www.openstreetmap.org/?mlat=%.5f&mlon=%.5f#map=16/%.5f/%.5f", p.latitude, p.longitude, p.latitude, p.longitude)
            val lines = mutableListOf("Mein Standort um $time:")
            listOfNotNull(place?.piste, place?.station).forEach { lines += it }
            altitude?.let { lines += "Höhe etwa ${it.roundToInt()} m" }
            lines += decimal(p) + (accuracy?.let { " (± ${it.roundToInt()} m)" } ?: "")
            lines += link
            return lines.joinToString("\n")
        }
    }
}
