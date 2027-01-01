package com.greg.skitracker.features.share

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.FileProvider
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.history.rememberDayData
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** Vorschau des Teilen-Bilds eines Skitags und Teilen-Knopf (wie `ShareDayView.swift`). */
@Composable
fun ShareDayScreen(dayID: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val data = rememberDayData(dayID)
    val image by produceState<Bitmap?>(null, data) {
        val d = data ?: return@produceState
        value = withContext(Dispatchers.Default) {
            ShareCard.render(d.day, d.points, d.segments, c.resort(d.day.resortID)?.manifest?.name)
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Skitag teilen", onBack = { nav.pop() })
        Column(
            Modifier.fillMaxSize().padding(Spacing.l),
            verticalArrangement = Arrangement.spacedBy(Spacing.xl, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            val bmp = image
            if (bmp == null) {
                CircularProgressIndicator(color = AppColors.accent)
                Text("Bild wird erstellt …", color = AppColors.textSecondary)
            } else {
                Box(Modifier.weight(1f, fill = false)) {
                    Image(
                        bmp.asImageBitmap(), "Teilen-Bild", contentScale = ContentScale.Fit,
                        modifier = Modifier.clip(RoundedCornerShape(Radius.l)),
                    )
                }
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    PrimaryButton("Bild teilen", Modifier.fillMaxWidth(), icon = Icons.Filled.Share) { share(context, bmp) }
                    if (data?.day?.mode == TrackingMode.SKI) {
                        SecondaryButton("Zu Strava", icon = Icons.Filled.DownhillSkiing) { nav.push(Screen.StravaExport(dayID)) }
                    }
                }
            }
        }
    }
}

/** Speichert das Bild im Cache und öffnet das Android-Teilen-Menü. */
private fun share(context: Context, bitmap: Bitmap) {
    val dir = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(dir, "Skitag.png")
    file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "image/png"
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, "Mein Skitag").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
