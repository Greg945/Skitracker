package com.greg.skitracker.features.restaurants

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppRouter.RestaurantFilter
import com.greg.skitracker.app.AppRouter.RestaurantSort
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.domain.ResortRestaurant
import com.greg.skitracker.core.domain.ResortRestaurant.Mood
import com.greg.skitracker.core.domain.ResortRestaurant.Service
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.FoldCard
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.features.map.GuideButton
import com.greg.skitracker.features.map.rememberMyLocation

private val Mood.title: String
    get() = when (this) {
        Mood.CALM -> "Gemütlich"
        Mood.LIVELY -> "Lebhaft"
        Mood.PARTY -> "Laut, Après-Ski"
    }

private val Mood.fill: Color
    get() = when (this) {
        Mood.CALM -> AppColors.markerSoft
        Mood.LIVELY -> AppColors.cobalt
        Mood.PARTY -> AppColors.violet
    }

private fun RestaurantFilter.accepts(r: ResortRestaurant) = when (this) {
    RestaurantFilter.ALL -> true
    RestaurantFilter.MENU -> r.menu != null
    RestaurantFilter.PARTY -> r.mood == Mood.PARTY || r.mood == Mood.LIVELY
    RestaurantFilter.CALM -> r.mood == Mood.CALM
}

private const val DISHES_SHOWN = 3

/** Berg → Übersicht → „Restaurants“: alle Hütten im Skigebiet mit Stimmung, Zeiten und Speisekarte. Im Skigebiet steht die nächste oben. */
@Composable
fun RestaurantsScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val router = c.router
    val resort = c.defaultResort
    val me = rememberMyLocation(context)?.takeIf { resort?.manifest?.contains(it) == true }
    val all = remember(c) { c.places.mapNotNull { p -> c.restaurants[p.id]?.let { p to it } } }
    val query = router.restaurantQuery
    val bySchnitzel = router.restaurantSort == RestaurantSort.SCHNITZEL
    val shown = all.filter { (p, r) -> router.restaurantFilter.accepts(r) && r.matches(query, p.title) }
        .map { (p, r) -> Triple(p, r, me?.let { GeoMath.distance(it, p.point) }) }
        .sortedWith(compareBy({ if (bySchnitzel) it.second.schnitzelIndex ?: Double.MAX_VALUE else 0.0 }, { it.third ?: 0.0 }, { it.first.title }))
    Column(Modifier.fillMaxSize().imePadding()) {
        ScreenHeader("Restaurants", onBack = { nav.pop() })
        Column(
            Modifier.fillMaxSize().verticalScroll(router.restaurantScroll)
                .padding(start = Spacing.l, end = Spacing.l, top = Spacing.s, bottom = Spacing.xxl),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            OutlinedTextField(
                query, { router.restaurantQuery = it }, Modifier.fillMaxWidth(),
                placeholder = { Text("Restaurant oder Gericht") }, singleLine = true,
                leadingIcon = { Icon(Icons.Filled.Search, null) },
                trailingIcon = { if (query.isNotEmpty()) IconButton({ router.restaurantQuery = "" }) { Icon(Icons.Filled.Close, "Suche leeren") } },
            )
            GroupPicker(
                router.restaurantFilter,
                listOf(RestaurantFilter.ALL to "Alle", RestaurantFilter.MENU to "Mit Karte", RestaurantFilter.PARTY to "Après-Ski", RestaurantFilter.CALM to "Gemütlich"),
                { router.restaurantFilter = it },
            )
            GroupPicker(
                router.restaurantSort,
                listOf(RestaurantSort.NEAREST to if (me != null) "Nächste zuerst" else "Nach Name", RestaurantSort.SCHNITZEL to "Schnitzelindex"),
                { router.restaurantSort = it },
            )
            if (bySchnitzel) Text("Günstigstes Schnitzel mit Pommes auf der Karte, ohne Kinderteller. Franken sind in Euro umgerechnet. Eine Jahreszahl heißt: von Fotos abgelesen, der Preis kann inzwischen höher sein.", fontSize = 13.sp, color = AppColors.textSecondary)
            if (shown.isEmpty()) Text("Nichts gefunden. Nicht von jedem Restaurant kennen wir die ganze Speisekarte.", color = AppColors.textSecondary)
            val firstUnknown = if (bySchnitzel) shown.firstOrNull { it.second.schnitzelIndex == null } else null
            for (entry in shown) {
                val (place, restaurant, distance) = entry
                if (entry === firstUnknown) SectionTitle("Schnitzelpreis unbekannt")
                RestaurantCard(place, restaurant, distance, query) { nav.push(Screen.Restaurant(place.id)) }
            }
            Text((if (me != null) "Entfernung in Luftlinie. " else "") + "Angaben vor allem von den Seiten der Restaurants und Bergbahnen, Stand 26.12.2026. Speisekarten mit Jahreszahl sind von Fotos in Google Maps abgelesen.", fontSize = 11.sp, color = AppColors.textTertiary)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RestaurantCard(place: ResortPlace, r: ResortRestaurant, distance: Double?, query: String, open: () -> Unit) {
    AppCard(padding = Spacing.m, onClick = open) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                Text(place.title, style = AppText.headline, color = AppColors.textPrimary)
                val facts = listOfNotNull(distance?.let { Format.distance(it) }, r.hours)
                if (facts.isNotEmpty()) Text(facts.joinToString(" · "), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
        }
        if (r.mood != null || r.menu != null) FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.xs), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            r.mood?.let { StickerChip(it.title, fill = it.fill) }
            r.menu?.let { menu -> StickerChip(listOfNotNull("Speisekarte", menu.photos).joinToString(" "), Icons.AutoMirrored.Filled.MenuBook, Color.White) }
            r.schnitzelIndexText?.let { StickerChip("Schnitzel $it") }
        }
        val hits = r.dishes(query)
        if (hits.isEmpty()) {
            if (r.specialties.isNotEmpty()) Text(r.specialties.joinToString(", "), fontSize = 13.sp, color = AppColors.textSecondary)
        } else {
            for (dish in hits.take(DISHES_SHOWN)) DishRow(dish, r.menu!!.currency)
            if (hits.size > DISHES_SHOWN) Text("und ${hits.size - DISHES_SHOWN} weitere", fontSize = 13.sp, color = AppColors.textSecondary)
        }
    }
}

/** Ein Restaurant: was es ist, wie laut es wird, Zeiten, hinführen, anrufen und die Speisekarte. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RestaurantScreen(id: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val place = c.places.firstOrNull { it.id == id }
    val r = c.restaurants[id]
    fun open(intent: Intent) { runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
    fun openPage(url: String) = open(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(place?.title ?: "Restaurant", onBack = { nav.pop() })
        if (place == null || r == null) return@Column
        PageScroll {
            AppCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Box(Modifier.size(44.dp).background(AppColors.pine, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Restaurant, null, tint = AppColors.onAccent, modifier = Modifier.size(22.dp))
                    }
                    FlowRow(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(Spacing.xs), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                        r.mood?.let { StickerChip(it.title, fill = it.fill) }
                        if (Service.TABLE in r.service) StickerChip("Bedienung", fill = Color.White)
                        if (Service.SELF in r.service) StickerChip("Selbstbedienung", fill = Color.White)
                    }
                }
                Text(r.summary, fontSize = 15.sp, color = AppColors.textPrimary)
                Text(r.moodNote ?: "Wie laut es dort ist, wissen wir nicht.", fontSize = 15.sp, color = AppColors.textSecondary)
            }
            GuideButton("Hierhin navigieren", NavigationService.Goal.Point(place.point, place.title))
            if (r.hours != null || r.kitchen != null || r.season != null) AppCard {
                r.hours?.let { ValueRow("Offen", it) }
                r.kitchen?.let { ValueRow("Warme Küche", it) }
                r.season?.let { ValueRow("Saison", it) }
            }
            val menu = r.menu
            if (menu == null) {
                if (r.specialties.isNotEmpty()) AppCard {
                    Text("Bekannt für", style = AppText.headline, color = AppColors.textPrimary)
                    for (s in r.specialties) Text("• $s", fontSize = 15.sp, color = AppColors.textPrimary)
                }
                Text("Eine Speisekarte mit Preisen haben wir nicht gefunden, weder auf den offiziellen Seiten noch auf Fotos.", fontSize = 13.sp, color = AppColors.textSecondary)
            } else {
                SectionTitle("Speisekarte")
                Text(menu.note, fontSize = 13.sp, color = AppColors.textSecondary)
                r.schnitzelIndexText?.let { AppCard { ValueRow("Schnitzelindex", it) } }
                for ((i, section) in menu.sections.withIndex()) FoldCard(section.title, "${section.items.size}", initiallyOpen = i == 0) {
                    section.items.forEachIndexed { k, dish ->
                        if (k > 0) HorizontalDivider(color = AppColors.stroke)
                        DishRow(dish, menu.currency)
                    }
                }
                SecondaryButton(if (menu.photos == null) "Original öffnen (PDF)" else "In Google Maps öffnen", icon = Icons.AutoMirrored.Filled.MenuBook) { openPage(menu.url) }
            }
            r.phone?.let { phone -> SecondaryButton(phone, icon = Icons.Filled.Call) { open(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + phone.filterNot { it == ' ' }))) } }
            SecondaryButton("Webseite", icon = Icons.AutoMirrored.Filled.OpenInNew) { openPage(r.web ?: r.source) }
        }
    }
}

@Composable
private fun DishRow(dish: ResortRestaurant.Dish, currency: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = Spacing.xs), horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Column(Modifier.weight(1f)) {
            Text(dish.name, fontSize = 15.sp, color = AppColors.textPrimary)
            dish.note?.let { Text(it, fontSize = 12.sp, color = AppColors.textSecondary) }
        }
        dish.price?.let { Text(ResortRestaurant.price(it, currency), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary) }
    }
}
