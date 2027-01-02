package com.greg.skitracker.features.profile

import android.content.Context
import android.location.Geocoder
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.ImeAction
import com.greg.skitracker.app.container
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.map.FriendPin
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.LinkRow
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.map.currentLocation
import com.greg.skitracker.infrastructure.HomeSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Kennung der Ferienwohnung unter den Pins der Karte. */
private const val HOME_ID = "home"

/** Marker der Ferienwohnung, null solange keine eingetragen ist. */
fun homePin(home: HomeSettings): FriendPin? = home.point?.let { FriendPin(HOME_ID, "W", "Ferienwohnung", it, "#B3261E", "") }

/** Profil → Ich: Zeile „Ferienwohnung“, öffnet die Eingabe. */
@Composable
fun HomeRow() {
    val c = LocalContext.current.container
    val home by c.settings.home.collectAsState()
    var editing by remember { mutableStateOf(false) }
    AppCard(padding = Spacing.m) {
        LinkRow("Ferienwohnung", Icons.Filled.Home, if (home.point == null) "Nicht eingetragen" else home.address.ifBlank { "Über den Standort gesetzt" }) { editing = true }
    }
    if (editing) HomeDialog { editing = false }
}

/** Adresse eingeben und suchen, oder den eigenen Standort nehmen. */
@Composable
fun HomeDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val home by c.settings.home.collectAsState()
    val scope = rememberCoroutineScope()
    var address by remember { mutableStateOf(home.address) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    // Andere Wohnung: Die von Hand gewählte Haltestelle daheim gilt nicht mehr.
    fun save(text: String, p: GeoPoint) {
        c.settings.updateHome { it.copy(address = text, latitude = p.latitude, longitude = p.longitude, stop = null) }
        onDismiss()
    }
    fun run(work: suspend () -> Unit) {
        if (busy) return
        problem = null; busy = true
        scope.launch { try { work() } finally { busy = false } }
    }
    fun search() {
        val text = address.trim()
        if (text.isEmpty()) return
        run {
            val center = c.defaultResort?.manifest?.center?.let { GeoPoint(it[1], it[0]) }
            val result = findAddress(context, text)
            val found = result.getOrNull()
            when {
                result.isFailure -> problem = "Die Suche braucht Internet und hat gerade nicht geklappt."
                found == null -> problem = "Adresse nicht gefunden. Schreib auch Postleitzahl und Ort dazu."
                center != null && GeoMath.distance(found, center) > MAX_DISTANCE -> problem = "Dieser Ort liegt weit weg vom Skigebiet. Schreib auch Postleitzahl und Ort dazu."
                else -> save(text, found)
            }
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton({ search() }, enabled = !busy && address.isNotBlank()) { Text(if (busy) "Sucht …" else "Speichern") } },
        dismissButton = { TextButton(onDismiss) { Text("Abbrechen") } },
        title = { Text("Ferienwohnung") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                OutlinedTextField(
                    address, { address = it }, Modifier.fillMaxWidth(), singleLine = true, label = { Text("Adresse mit Ort") },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { search() }),
                )
                problem?.let { Banner(it, AppColors.danger, Icons.Filled.Info) }
                SecondaryButton("Ich bin gerade dort", icon = Icons.Filled.MyLocation) {
                    run {
                        val p = currentLocation(context)
                        if (p == null) problem = "Kein Standort. Geh kurz ans Fenster oder nach draußen." else save("", p)
                    }
                }
                if (home.point != null) SecondaryButton("Entfernen", icon = Icons.Filled.Delete, tint = AppColors.danger) {
                    c.settings.updateHome { HomeSettings(valleyStop = it.valleyStop) }
                    onDismiss()
                }
            }
        },
    )
}

/** Weiter weg vom Skigebiet ist es fast sicher ein gleichnamiger Ort. */
private const val MAX_DISTANCE = 60_000.0

/** Ort zur Adresse über den Adressdienst des Handys (braucht Netz). Fehler = Dienst nicht erreichbar, null = nichts gefunden. */
private suspend fun findAddress(context: Context, text: String): Result<GeoPoint?> = withContext(Dispatchers.IO) {
    runCatching {
        check(Geocoder.isPresent())
        @Suppress("DEPRECATION") // Die neue Form gibt es erst ab Android 13
        Geocoder(context, java.util.Locale.GERMANY).getFromLocationName(text, 1)?.firstOrNull()?.let { GeoPoint(it.latitude, it.longitude) }
    }
}
