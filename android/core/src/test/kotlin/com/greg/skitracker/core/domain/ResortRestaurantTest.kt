package com.greg.skitracker.core.domain

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Die mitgelieferte Restaurantliste von Ischgl gegen die Orte auf der Karte. */
class ResortRestaurantTest {
    private val resorts = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts")
    private val restaurants = ResortRestaurant.parse(File("../app/src/main/assets/Resorts/ischgl/ischgl.restaurants.json").readText()).restaurants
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
    fun pricesReadLikeOnTheMenu() {
        assertEquals("21 €", ResortRestaurant.price(21.0, "EUR"))
        assertEquals("8,50 €", ResortRestaurant.price(8.5, "EUR"))
        assertEquals("9,05 CHF", ResortRestaurant.price(9.05, "CHF"))
    }
}
