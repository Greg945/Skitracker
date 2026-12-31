package com.greg.skitracker.features.debug

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.log.RecordingLog
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** Liste der Protokolle (Einstellungen → Entwickler). */
@Composable
fun RecordingLogsScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val files = remember { c.recordingLog.files() }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Protokolle", onBack = { nav.pop() })
        LazyColumn(Modifier.fillMaxSize().padding(horizontal = Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (files.isEmpty()) item { Text("Noch kein Protokoll. Es entsteht mit der ersten Aufzeichnung.", color = AppColors.textSecondary) }
            items(files) { f ->
                Row(Modifier.fillMaxWidth().pressable { nav.push(Screen.RecordingLog(f.name)) }.padding(vertical = Spacing.s)) {
                    Text(f.name, Modifier.weight(1f), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                    Text("${f.size / 1024} KB", color = AppColors.textSecondary)
                }
            }
        }
    }
}

/** Ein Protokoll, nach Bereich filterbar (wie `RecordingLogView.swift`). */
@Composable
fun RecordingLogScreen(name: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val file = remember(name) { File(c.recordingLog.directory, "$name.log") }
    val lines by produceState(emptyList<RecordingLog.Line>(), file) { value = withContext(Dispatchers.IO) { RecordingLog.lines(file) } }
    var tag by rememberSaveable { mutableStateOf("ALLE") }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(name, onBack = { nav.pop() }) {
            IconButton(onClick = {
                val dir = File(context.cacheDir, "share").apply { mkdirs() }
                val copy = File(dir, "Skitracker_Protokoll_$name.txt").also { file.copyTo(it, overwrite = true) }
                val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", copy)
                val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_STREAM, uri); addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION) }
                context.startActivity(Intent.createChooser(send, "Protokoll").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }) { Icon(Icons.Filled.Share, "Teilen", tint = AppColors.accentText) }
        }
        val tags = listOf("ALLE") + lines.map { it.tag }.filter { it.isNotEmpty() }.distinct()
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Spacing.l, vertical = Spacing.s), horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            for (t in tags) Text(
                t, Modifier.background(if (t == tag) AppColors.cobalt else AppColors.field, CircleShape).pressable { tag = t }.padding(horizontal = Spacing.m, vertical = Spacing.xs),
                fontSize = 12.sp, fontWeight = FontWeight.Bold, color = if (t == tag) androidx.compose.ui.graphics.Color.White else AppColors.textPrimary,
            )
        }
        LazyColumn(Modifier.fillMaxSize().padding(horizontal = Spacing.l)) {
            items(lines.filter { tag == "ALLE" || it.tag == tag }) { l ->
                Row(Modifier.padding(vertical = 2.dp)) {
                    Text(l.time.take(8), Modifier.width(64.dp), fontSize = 11.sp, fontFamily = FontFamily.Monospace, color = AppColors.textTertiary)
                    Text(l.tag, Modifier.width(52.dp), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
                    Text(l.text, fontSize = 12.sp, color = AppColors.textPrimary)
                }
            }
        }
    }
}
