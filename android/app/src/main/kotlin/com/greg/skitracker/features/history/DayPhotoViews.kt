package com.greg.skitracker.features.history

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.ExifInterface
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.greg.skitracker.app.container
import com.greg.skitracker.core.store.DayPhotos
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.Spacing
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.max

/** Lange Seite der gespeicherten Fotos in Pixeln: scharf am Handy, rund 0,5 MB. */
private const val MAX_SIDE = 1920

private fun decode(source: ImageDecoder.Source, side: Int): Bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
    val scale = side.toDouble() / max(info.size.width, info.size.height)
    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
    if (scale < 1) decoder.setTargetSize(max(1, (info.size.width * scale).toInt()), max(1, (info.size.height * scale).toInt()))
}

/** Aufnahmezeit aus den Bilddaten, null wenn sie fehlt (z. B. bei Bildschirmfotos). */
private fun takenAt(context: Context, uri: Uri): Double? = runCatching {
    val text = context.contentResolver.openInputStream(uri)?.use { ExifInterface(it).getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) } ?: return null
    LocalDateTime.parse(text, DateTimeFormatter.ofPattern("yyyy:MM:dd HH:mm:ss")).atZone(ZoneId.systemDefault()).toEpochSecond().toDouble()
}.getOrNull()

/** Verkleinert ein Foto und legt es beim Tag ab. */
private suspend fun store(context: Context, dayID: String, uri: Uri, fallback: Double): Boolean = withContext(Dispatchers.IO) {
    val bitmap = runCatching { decode(ImageDecoder.createSource(context.contentResolver, uri), MAX_SIDE) }.getOrNull() ?: return@withContext false
    context.container.dayPhotos.add(dayID, takenAt(context, uri) ?: fallback) { f ->
        f.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 84, it)) }
    }
}

/** Fotos eines Tages; lädt neu, sobald welche dazukommen oder verschwinden. */
@Composable
private fun rememberDayPhotos(dayID: String): List<DayPhotos.Photo> {
    val photos = LocalContext.current.container.dayPhotos
    val revision by photos.revision.collectAsState()
    val list by produceState(emptyList<DayPhotos.Photo>(), dayID, revision) { value = withContext(Dispatchers.IO) { photos.of(dayID) } }
    return list
}

/** Wählt Fotos aus der Galerie für einen Tag. Braucht keine Berechtigung, die App sieht nur die gewählten. */
@Composable
fun rememberPhotoPicker(dayID: String, dayStart: Double?): () -> Unit {
    val context = LocalContext.current
    val c = context.container
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(DayPhotos.LIMIT)) { uris ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        c.scope.launch {
            val saved = uris.count { store(context.applicationContext, dayID, it, dayStart ?: (System.currentTimeMillis() / 1000.0)) }
            val text = when {
                saved < uris.size && c.dayPhotos.room(dayID) == 0 -> "Mehr als ${DayPhotos.LIMIT} Fotos je Tag gehen nicht"
                saved < uris.size -> "${uris.size - saved} von ${uris.size} Fotos ließen sich nicht lesen"
                else -> null
            }
            text?.let { withContext(Dispatchers.Main) { Toast.makeText(context.applicationContext, it, Toast.LENGTH_LONG).show() } }
        }
    }
    return { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
}

/** Öffnet die Kamera des Handys und legt das Foto beim laufenden Tag ab. */
@Composable
fun rememberPhotoCamera(dayID: String?): () -> Unit {
    val context = LocalContext.current
    val c = context.container
    // Die Kamera kann die App aus dem Speicher drängen: Der Tag muss das überleben, die Datei hat deshalb einen festen Namen.
    var target by rememberSaveable { mutableStateOf<String?>(null) }
    val file = remember { File(File(context.cacheDir, "photos").apply { mkdirs() }, "camera.jpg") }
    val uri = remember { FileProvider.getUriForFile(context, "${context.packageName}.files", file) }
    fun say(text: String) = Toast.makeText(context.applicationContext, text, Toast.LENGTH_LONG).show()
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { taken ->
        val day = target
        if (!taken || day == null) return@rememberLauncherForActivityResult
        c.scope.launch {
            val saved = store(context.applicationContext, day, uri, System.currentTimeMillis() / 1000.0)
            file.delete()
            withContext(Dispatchers.Main) {
                say(if (saved) "Foto beim Skitag gespeichert" else if (c.dayPhotos.room(day) == 0) "Mehr als ${DayPhotos.LIMIT} Fotos je Tag gehen nicht" else "Foto ließ sich nicht speichern")
            }
        }
    }
    fun open() { runCatching { camera.launch(uri) }.onFailure { say("Keine Kamera-App gefunden") } }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { if (it) open() else say("Ohne Kamera-Erlaubnis geht kein Foto") }
    return {
        target = dayID
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) open() else ask.launch(Manifest.permission.CAMERA)
    }
}

@Composable
private fun rememberPhoto(file: File, side: Int): ImageBitmap? {
    val image by produceState<ImageBitmap?>(null, file, side) {
        value = withContext(Dispatchers.IO) { runCatching { decode(ImageDecoder.createSource(file), side).asImageBitmap() }.getOrNull() }
    }
    return image
}

/** Schmale Reihe mit den Fotos des Tages. Gibt es keine, erscheint nichts. [place] sagt, wo ein Foto entstanden ist. */
@Composable
fun DayPhotoStrip(dayID: String, place: (Double) -> String? = { null }) {
    val photos = rememberDayPhotos(dayID)
    var open by rememberSaveable { mutableStateOf<Int?>(null) }
    if (photos.isEmpty()) return
    LazyRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        itemsIndexed(photos, key = { _, p -> p.file.name }) { i, p ->
            Box(Modifier.size(64.dp).clip(RoundedCornerShape(Radius.s)).background(AppColors.field).clickable { open = i }) {
                rememberPhoto(p.file, 320)?.let { Image(it, "Foto um ${Format.time(p.time)}", Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
            }
        }
    }
    open?.let { PhotoViewer(photos, it, place) { open = null } }
}

@Composable
private fun PhotoViewer(photos: List<DayPhotos.Photo>, start: Int, place: (Double) -> String?, onClose: () -> Unit) {
    val store = LocalContext.current.container.dayPhotos
    val pager = rememberPagerState(start.coerceIn(photos.indices)) { photos.size }
    var confirm by remember { mutableStateOf(false) }
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Column(Modifier.fillMaxSize().background(Color.Black).systemBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.s), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClose) { Icon(Icons.Filled.Close, "Schließen", tint = Color.White) }
                val p = photos.getOrNull(pager.currentPage)
                Text(
                    p?.let { listOfNotNull(Format.time(it.time), place(it.time)).joinToString(" · ") } ?: "", Modifier.weight(1f),
                    fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Color.White, maxLines = 1,
                )
                IconButton({ confirm = true }) { Icon(Icons.Filled.Delete, "Foto löschen", tint = Color.White) }
            }
            HorizontalPager(pager, Modifier.fillMaxSize(), key = { photos.getOrNull(it)?.file?.name ?: it }) { i ->
                photos.getOrNull(i)?.let { p -> rememberPhoto(p.file, MAX_SIDE)?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit) } }
            }
        }
        if (confirm) AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text("Foto löschen?") },
            text = { Text("Es verschwindet nur aus Skitracker, nicht aus deiner Galerie.") },
            confirmButton = {
                TextButton({
                    confirm = false
                    photos.getOrNull(pager.currentPage)?.let(store::delete)
                    if (photos.size == 1) onClose()
                }) { Text("Löschen", color = AppColors.danger) }
            },
            dismissButton = { TextButton({ confirm = false }) { Text("Abbrechen") } },
        )
    }
}
