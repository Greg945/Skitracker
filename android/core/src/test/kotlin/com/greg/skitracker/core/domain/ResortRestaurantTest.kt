package com.greg.skitracker.core.domain

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Die mitgelieferte Restaurantliste von Ischgl gegen die Orte auf der Karte. */
class ResortRestaurantTest {
    private val resorts = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts")
    private val restaurants = ResortRestaurant.parse(File("../../ios/Skitracker/Resources/Resorts/ischgl/ischgl.restaurants.json").readText()).restaurants
    private val huts = ResortPlace.parse(File(resorts, "ischgl/ischgl.pois.json").readText()).places.filter { it.kind == ResortPlace.Kind.HUT }

    @Test
    fun everyHutOnTheMapHasAnEntry() {
        assertEquals(huts.map { it.id }.toSet(), restaurants.map { it.id }.toSet())
        assertEquals(restaurants.size, restaurants.map { it.id }.toSet().size)
    }

    @Test
    fun menusAreComplete() {
        val menus = restaurants.mapNotNull { it.menu }
        assertTrue(menus.isNotEmpty())
        for (menu in menus) {
            assertTrue(menu.url.startsWith("https://"))
            assertEquals(menu.photos != null, menu.url.startsWith("https://www.google.com/maps"))
            assertTrue(menu.photos == null || "Google Maps" in menu.note)
            assertTrue(menu.currency in setOf("EUR", "CHF"))
            assertTrue(menu.sections.all { s -> s.items.isNotEmpty() && s.items.all { (it.price ?: 1.0) in 1.0..300.0 } })
        }
        // Zu jeder Stimmung steht dabei, woran sie festgemacht ist.
        assertTrue(restaurants.all { (it.mood == null) == (it.moodNote == null) })
    }

    @Test
    fun searchFindsNamesAndDishes() {
        val hut = ResortRestaurant("x", "", source = "", specialties = listOf("Fondue"),
            menu = ResortRestaurant.Menu("https://x", "EUR", "", listOf(ResortRestaurant.Section("Süß", listOf(ResortRestaurant.Dish("Kaiserschmarren", 21.0))))))
        assertTrue(hut.matches("", "Alm"))
        assertTrue(hut.matches(" alm ", "Alm"))
        assertTrue(hut.matches("fondue", "Alm"))
        assertTrue(hut.matches("kaiser", "Alm"))
        assertFalse(hut.matches("Pizza", "Alm"))
        assertEquals(1, hut.dishes("KAISER").size)
        assertTrue(hut.dishes(" ").isEmpty())
    }

    @Test
    fun schnitzelIndexIsTheCheapestAdultSchnitzelWithFries() {
        fun dish(name: String, price: Double?, note: String? = null) = ResortRestaurant.Dish(name, price, note)
        fun hut(euro: Double, vararg dishes: ResortRestaurant.Dish) = ResortRestaurant("x", "", source = "", menu = ResortRestaurant.Menu(
            "https://x", "CHF", "", listOf(
                ResortRestaurant.Section("Fleisch", dishes.toList()),
                ResortRestaurant.Section("Kinder", listOf(dish("Kleines Schnitzel mit Pommes", 12.0))),
            ), euro))
        val hut = hut(1.08, dish("Wiener Schnitzel", 39.0, "mit Pommes frites"), dish("Schweineschnitzel mit Pommes", 32.0),
            dish("Schnitzel", 20.0, "mit Kartoffeln"), dish("Schnitzel mit Pommes", null), dish("Burger", 15.0, "mit Pommes"))
        assertEquals("Schweineschnitzel mit Pommes", hut.schnitzel?.name)
        assertEquals(34.56, hut.schnitzelIndex!!, 0.001)
        assertEquals("ca. 35 €", hut.schnitzelIndexText)
        assertEquals("28,50 €", hut(1.0, dish("Schnitzel mit Pommes", 28.5)).schnitzelIndexText)
        assertNull(hut(1.0, dish("Burger", 15.0, "mit Pommes")).schnitzelIndex)
        assertNull(ResortRestaurant("x", "", source = "").schnitzelIndexText)
    }

    @Test
    fun schnitzelIndexOfIschgl() {
        val index = restaurants.filter { it.schnitzelIndex != null }.associate { it.id to it.schnitzelIndexText }
        assertEquals(mapOf(
            "way/51031836" to "37 €", "way/51031829" to "32 €", "node/247908421" to "32 €", "node/249309600" to "32 €",
            "way/246634811" to "32 €", "way/138957834" to "34 €", "node/14078067771" to "ca. 35 €",
            // Von Fotos in Google Maps abgelesen.
            "way/138957448" to "21,50 €", "node/428167851" to "22,50 €", "way/246649713" to "22,90 €", "way/51030778" to "23 €",
            "node/324007508" to "26 €", "node/14078067783" to "ca. 33 €",
        ), index)
    }

    @Test
    fun pagesOpenInGerman() {
        assertTrue(restaurants.flatMap { listOfNotNull(it.web, it.source) }.none { "/en/" in it })
    }

    @Test
    fun pricesReadLikeOnTheMenu() {
        assertEquals("21 €", ResortRestaurant.price(21.0, "EUR"))
        assertEquals("8,50 €", ResortRestaurant.price(8.5, "EUR"))
        assertEquals("9,05 CHF", ResortRestaurant.price(9.05, "CHF"))
    }
}
