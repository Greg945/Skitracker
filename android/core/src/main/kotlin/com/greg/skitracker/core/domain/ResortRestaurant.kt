package com.greg.skitracker.core.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Was man über eine Hütte wissen will, bevor man hinfährt: Stimmung, Zeiten und Speisekarte (`<id>.restaurants.json`,
 * Format in `docs/formats.md`). Name und Ort stehen im [ResortPlace] mit derselben [id].
 */
@Serializable
data class ResortRestaurant(
    val id: String,
    val summary: String,
    val service: List<Service> = emptyList(),
    /** null = dazu wurde nichts gefunden. */
    val mood: Mood? = null,
    /** Woran die Stimmung festgemacht ist. */
    val moodNote: String? = null,
    val season: String? = null,
    val hours: String? = null,
    /** Warme Küche. */
    val kitchen: String? = null,
    val phone: String? = null,
    val web: String? = null,
    /** Seite, von der die Angaben stammen. */
    val source: String,
    /** Wofür das Haus wirbt, ohne Preise. */
    val specialties: List<String> = emptyList(),
    /** null = keine Karte gefunden, weder beim Haus noch auf Fotos. */
    val menu: Menu? = null,
) {
    @Serializable
    enum class Service { @SerialName("table") TABLE, @SerialName("self") SELF }

    @Serializable
    enum class Mood { @SerialName("calm") CALM, @SerialName("lively") LIVELY, @SerialName("party") PARTY }

    @Serializable
    data class Menu(
        val url: String,
        val currency: String,
        val note: String,
        val sections: List<Section>,
        /** So viele Euro zählt eine Einheit von [currency]: der Kurs, oder 1, wenn das Haus in Euro dieselben Zahlen verlangt. */
        val euro: Double = 1.0,
        /** Jahr des ältesten Fotos, wenn die Karte aus Fotos in Google Maps abgelesen ist. null = Karte des Hauses als PDF. */
        val photos: Int? = null,
    )

    @Serializable
    data class Section(val title: String, val items: List<Dish>) {
        val isForKids: Boolean get() = title.startsWith("Kinder")
    }

    @Serializable
    data class Dish(val name: String, val price: Double? = null, val note: String? = null)

    val dishes: List<Dish> get() = menu?.sections.orEmpty().flatMap { it.items }

    /** Günstigstes Schnitzel mit Pommes auf der Karte, ohne Kinderteller. null = keins bekannt. */
    val schnitzel: Dish?
        get() = menu?.sections.orEmpty().filter { !it.isForKids }.flatMap { it.items }
            .filter { it.price != null && it.name.contains("Schnitzel", ignoreCase = true) && "${it.name} ${it.note}".contains("Pommes", ignoreCase = true) }
            .minByOrNull { it.price!! }

    /** Schnitzelindex: Preis von [schnitzel] in Euro, damit sich Häuser in Österreich und der Schweiz vergleichen lassen. */
    val schnitzelIndex: Double? get() = schnitzel?.price?.let { it * menu!!.euro }

    /** „32 €“, umgerechnet und gerundet „ca. 35 €“. */
    val schnitzelIndexText: String?
        get() = schnitzelIndex?.let { if (menu!!.euro == 1.0) price(it, "EUR") else "ca. ${price(Math.round(it).toDouble(), "EUR")}" }

    /** Gerichte zur Suche. Groß- und Kleinschreibung zählt nicht. */
    fun dishes(query: String): List<Dish> = query.trim().let { q -> if (q.isEmpty()) emptyList() else dishes.filter { it.name.contains(q, ignoreCase = true) } }

    /** Passt das Haus zur Suche, über den Namen, ein Gericht oder eine Spezialität? */
    fun matches(query: String, name: String): Boolean {
        val q = query.trim()
        return q.isEmpty() || name.contains(q, ignoreCase = true) || specialties.any { it.contains(q, ignoreCase = true) } || dishes(q).isNotEmpty()
    }

    @Serializable
    data class File(val asOf: String, val restaurants: List<ResortRestaurant>)

    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        fun parse(text: String): File = json.decodeFromString(File.serializer(), text)

        /** „21 €“, „8,50 €“, „9,50 CHF“. */
        fun price(value: Double, currency: String): String {
            val cents = Math.round(value * 100)
            val number = if (cents % 100 == 0L) "${cents / 100}" else "${cents / 100},${(cents % 100).toString().padStart(2, '0')}"
            return "$number ${if (currency == "EUR") "€" else currency}"
        }
    }
}
