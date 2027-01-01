package com.greg.skitracker.features.mountain

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.OpenInBrowser
import androidx.compose.material.icons.filled.Panorama
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.ResortWebcam
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.rememberPageScroll

/** Berg → Übersicht → „Webcams“: Liste der Kameras, höchste zuerst. Antippen öffnet den Browser, die App lädt selbst nichts. */
@Composable
fun WebcamsScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val file = remember { c.defaultResort?.let { c.assets.webcams(it.id) } }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        ScreenHeader("Webcams", onBack = { nav.pop() })
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l).padding(bottom = Spacing.xxl).navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            Text("Antippen öffnet die Kamera im Browser. Dafür brauchst du Internet.", fontSize = 13.sp, color = AppColors.textSecondary)
            AppCard(padding = Spacing.m) {
                file?.webcams.orEmpty().forEachIndexed { i, cam ->
                    if (i > 0) HorizontalDivider(color = AppColors.field)
                    WebcamRow(cam) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(cam.url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
                }
            }
            Text("Kameras von ischgl.com", fontSize = 11.sp, color = AppColors.textTertiary)
        }
    }
}

@Composable
private fun WebcamRow(cam: ResortWebcam, onClick: () -> Unit) {
    val (icon, kind) = when (cam.kind) {
        ResortWebcam.Kind.PANORAMA -> Icons.Filled.Panorama to "360°-Rundblick"
        ResortWebcam.Kind.LIVE -> Icons.Filled.LiveTv to "Live-Video"
        ResortWebcam.Kind.WEBCAM -> Icons.Filled.PhotoCamera to "Standbild"
    }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).pressable(onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Icon(icon, null, tint = AppColors.cobalt, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f)) {
            Text(cam.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text(listOfNotNull(cam.elevation?.let { Format.altitude(it) }, kind).joinToString(" · "), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        Icon(Icons.Filled.OpenInBrowser, "im Browser öffnen", tint = AppColors.textTertiary, modifier = Modifier.size(16.dp))
    }
}
