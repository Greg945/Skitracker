package com.greg.skitracker.features.safety

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Looper
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.LocationOff
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.safety.EmergencyContact
import com.greg.skitracker.core.safety.EmergencyLocator
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.infrastructure.LiveLocationSource
import kotlinx.coroutines.delay
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.RoundedCornerShape

/** Eine Position für den Notfall. */
data class EmergencyFix(val point: GeoPoint, val altitude: Double?, val accuracy: Double?, val time: Double)

/** Notfall (wie `EmergencyView.swift`): wo du bist, in Worten und Koordinaten, und wen du anrufst. */
@Composable
fun EmergencyScreen() {
    val nav = navigator
    val fix = rememberEmergencyFix()
    val context = LocalContext.current
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Notfall", onBack = { nav.pop() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.l)) {
            if (fix != null) {
                EmergencyPanel(fix)
            } else {
                val denied = ContextCompat.checkSelfPermission(context, android.Manifest.permission.ACCESS_FINE_LOCATION) != android.content.pm.PackageManager.PERMISSION_GRANTED
                Banner(if (denied) "Kein Zugriff auf den Standort. Gib die Pistennummer vom nächsten Schild durch." else "Standort wird gesucht …",
                    AppColors.danger, Icons.Filled.LocationOff)
                EmergencyCalls(null)
            }
            AppCard {
                Text("Am Telefon", style = AppText.title, color = AppColors.textPrimary)
                Text("1. Wo genau? Den Text oben vorlesen.\n2. Was ist passiert, wie viele sind verletzt?\n3. Dranbleiben, bis die Leitstelle auflegt.",
                    fontSize = 14.sp, color = AppColors.textSecondary)
                Text("Unfallstelle absichern: gekreuzte Ski ein Stück oberhalb in den Schnee stecken.", fontSize = 14.sp, color = AppColors.textSecondary)
            }
        }
    }
}

/** Position aus der Aufnahme oder vom GPS, die frischere zählt. Nie aus einem Replay. */
@SuppressLint("MissingPermission")
@Composable
fun rememberEmergencyFix(): EmergencyFix? {
    val context = LocalContext.current
    val c = context.container
    var fix by remember { mutableStateOf<EmergencyFix?>(null) }
    val live by c.tracking.live.collectAsState()
    val replay = c.settings.source.value.replayFileName != null
    LaunchedEffect(live.sensors.location) {
        val r = live.sensors.location ?: return@LaunchedEffect
        if (replay || !live.isRecording) return@LaunchedEffect
        if (fix == null || r.timestamp > fix!!.time) fix = EmergencyFix(r.coordinate, r.altitude, r.horizontalAccuracy, r.timestamp)
    }
    DisposableEffect(Unit) {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val listener = LocationListener { l ->
            // Höhe über dem Meer wie in der Aufnahme. Android meldet sie über dem Ellipsoid, in den Alpen rund 47 m zu hoch.
            val r = LiveLocationSource.reading(l)
            if (fix == null || r.timestamp > fix!!.time) fix = EmergencyFix(r.coordinate, r.altitude, r.horizontalAccuracy.takeIf { l.hasAccuracy() }, r.timestamp)
        }
        runCatching {
            lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)?.let { listener.onLocationChanged(it) }
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2_000L, 0f, listener, Looper.getMainLooper())
        }
        onDispose { lm.removeUpdates(listener) }
    }
    return fix
}

/** Ort in Worten, Koordinaten, Nummern und Verschicken. Auch im Sturz-Hinweis. */
@Composable
fun EmergencyPanel(fix: EmergencyFix, warnsWhenStale: Boolean = true) {
    val context = LocalContext.current
    val locator = context.container.emergencyLocator
    val place = remember(fix.point) { locator?.place(fix.point) }
    var copied by remember { mutableStateOf(false) }
    var now by remember { mutableStateOf(System.currentTimeMillis() / 1000.0) }
    LaunchedEffect(Unit) { while (true) { delay(5000); now = System.currentTimeMillis() / 1000.0 } }
    val stale = now - fix.time > STALE_FIX
    // Ein alter Standort trägt sein Alter mit, damit ihn niemand für den jetzigen hält
    val message = EmergencyLocator.message(fix.point, place, fix.altitude, fix.accuracy,
        Format.time(fix.time) + if (stale) " (vor ${fixAge(now - fix.time)})" else "")
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.l)) {
        if (stale && warnsWhenStale) Banner("Dieser Standort ist ${fixAge(now - fix.time)} alt und zeigt nicht, wo du jetzt bist. Geh wenn möglich ins Freie, dann kommt ein neuer.",
            AppColors.danger, Icons.Filled.Warning)
        AppCard {
            Text(place?.piste ?: "Keine Piste in der Nähe", style = AppText.title, color = AppColors.textPrimary)
            place?.station?.let { Text(it, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary) }
            SelectionContainer {
                Column {
                    Text(EmergencyLocator.decimal(fix.point), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                    Text(EmergencyLocator.degrees(fix.point), fontSize = 14.sp, color = AppColors.textSecondary)
                    val age = now - fix.time
                    Text(listOfNotNull(fix.altitude?.let { Format.altitude(it) }, fix.accuracy?.let { "± ${it.toInt()} m" },
                        if (age < 10) "gerade eben" else "vor ${fixAge(age)}").joinToString(" · "), fontSize = 14.sp, color = AppColors.textSecondary)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                TextButton(onClick = {
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, message), "Standort senden"))
                }) { Icon(Icons.Filled.Share, null, tint = AppColors.accentText); Spacer(Modifier.width(Spacing.xs)); Text("Standort senden", color = AppColors.accentText, fontWeight = FontWeight.Bold) }
                TextButton(onClick = {
                    (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Standort", message))
                    copied = true
                }) { Text(if (copied) "Kopiert" else "Kopieren", color = AppColors.accentText, fontWeight = FontWeight.Bold) }
            }
        }
        EmergencyCalls(place)
    }
}

/** Anrufen: die zuständige Pistenrettung groß, der Rest darunter. Nummern werden nie abgeschnitten (wie iOS 4.81). */
@Composable
fun EmergencyCalls(place: EmergencyLocator.Place?) {
    val context = LocalContext.current
    val contacts = context.container.emergencyLocator?.contacts(place) ?: EmergencyContact.general
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
        contacts.forEachIndexed { i, contact ->
            val first = i == 0
            val shape = RoundedCornerShape(Radius.m)
            Row(
                Modifier.fillMaxWidth().background(if (first) AppColors.ink else AppColors.surface, shape).border(2.dp, AppColors.ink, shape)
                    .pressable { context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:${contact.dial}"))) }
                    .padding(horizontal = Spacing.l, vertical = Spacing.m),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
            ) {
                val tint = if (first) Color.White else AppColors.danger
                Icon(Icons.Filled.Phone, null, tint = tint, modifier = Modifier.size(20.dp))
                Text(contact.title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = if (first) Color.White else AppColors.textPrimary)
                Text(contact.number, fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = if (first) Color.White else AppColors.textPrimary, softWrap = false)
            }
        }
    }
}

/** Ab diesem Alter (s) warnt die Notfall-Seite, dass der Standort veraltet ist. */
private const val STALE_FIX = 10 * 60.0

/** Alter des Standorts: „40 s“, „5 min“, „14 h 14 min“, nie wie eine Uhrzeit. */
private fun fixAge(seconds: Double): String = if (seconds < 60) "${seconds.toInt()} s" else Format.hoursMinutes(seconds)
