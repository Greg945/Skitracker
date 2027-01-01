package com.greg.skitracker.features.share

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.FitActivity
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.history.rememberDayData
import com.greg.skitracker.infrastructure.StravaFiles
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

private const val UPLOAD_PAGE = "https://www.strava.com/upload/select"

/**
 * Skitag zu Strava bringen (wie `StravaExportView.swift`): legt eine FIT-Datei in „Downloads/Skitracker/Strava“ ab und öffnet
 * Stravas Seite zum Hochladen. Ohne Anmeldung in der App, denn Stravas Schnittstelle gibt es nur mit bezahltem Abo.
 */
@Composable
fun StravaExportScreen(dayID: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val source by c.settings.source.collectAsState()
    val sport = if (source.stravaSnowboard) FitActivity.Sport.SNOWBOARD else FitActivity.Sport.SKI
    val data = rememberDayData(dayID)
    var file by remember { mutableStateOf<StravaFiles.Saved?>(null) }
    var failed by remember { mutableStateOf(false) }

    LaunchedEffect(data, sport) {
        val d = data ?: return@LaunchedEffect
        file = null
        failed = false
        val saved = withContext(Dispatchers.IO) {
            runCatching {
                val day = d.day
                FitActivity(d.points, sport, day.distance, day.ascent, day.descent, day.maxSpeed).data()
                    ?.let { StravaFiles.save(context, FitActivity.fileName(day.startDate), it) }
            }.getOrNull()
        }
        ensureActive()   // Sportart inzwischen gewechselt: Der neue Lauf meldet sich selbst.
        file = saved
        failed = saved == null
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Zu Strava", onBack = { nav.pop() })
        PageScroll {
            GroupPicker(
                sport, listOf(FitActivity.Sport.SKI to "Ski", FitActivity.Sport.SNOWBOARD to "Snowboard"),
                { new -> c.settings.updateSource { it.copy(stravaSnowboard = new == FitActivity.Sport.SNOWBOARD) } },
            )
            val saved = file
            AppCard {
                Step(1, "Tippe auf „Strava öffnen“ und melde dich im Browser an.")
                Step(2, "Tippe dort auf „Datei auswählen“.")
                Step(3, if (saved != null) "Wähle Downloads → Skitracker → Strava → ${saved.name}." else "Wähle Downloads → Skitracker → Strava und die Datei dieses Tages.")
            }
            when {
                failed -> Banner(
                    "Die Datei ließ sich nicht erstellen. Hat der Tag Trackpunkte, und ist noch Speicher frei?", AppColors.accentText, Icons.Filled.Warning,
                )
                saved != null -> {
                    PrimaryButton("Strava öffnen", icon = Icons.AutoMirrored.Filled.OpenInNew) {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(UPLOAD_PAGE))) }
                    }
                    SecondaryButton("Datei teilen", icon = Icons.Filled.Share) { share(context, saved) }
                }
                else -> Box(Modifier.fillMaxWidth().heightIn(min = 56.dp), contentAlignment = Alignment.Center) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        CircularProgressIndicator(color = AppColors.accent)
                        Text("Datei wird erstellt …", color = AppColors.textSecondary)
                    }
                }
            }
            Text(
                "Zeigt Strava nach dem Anmelden die Startseite, tippe hier noch einmal auf „Strava öffnen“. Die Datei enthält deinen genauen Weg mit Uhrzeit. Wer ihn sieht, stellst du bei Strava ein.",
                fontSize = 13.sp, color = AppColors.textSecondary,
            )
        }
    }
}

@Composable
private fun Step(number: Int, text: String) {
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Text("$number", Modifier.alignByBaseline(), fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.accentText)
        Text(text, Modifier.weight(1f).alignByBaseline(), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
    }
}

private fun share(context: Context, file: StravaFiles.Saved) {
    val send = Intent(Intent.ACTION_SEND).apply {
        type = StravaFiles.MIME
        putExtra(Intent.EXTRA_STREAM, file.uri)
        clipData = ClipData.newRawUri(file.name, file.uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    runCatching { context.startActivity(Intent.createChooser(send, "Datei teilen").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}
