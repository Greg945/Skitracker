package com.greg.skitracker.infrastructure

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.net.Uri
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Eigenes Profilbild: quadratisch zugeschnitten und verkleinert in [file]. Es verlässt das Handy nicht. */
class ProfilePhoto(private val context: Context, private val file: File, scope: CoroutineScope) {
    private val _image = MutableStateFlow<ImageBitmap?>(null)
    val image: StateFlow<ImageBitmap?> = _image.asStateFlow()

    init {
        scope.launch(Dispatchers.IO) {
            val stored = if (file.exists()) BitmapFactory.decodeFile(file.absolutePath)?.asImageBitmap() else null
            _image.compareAndSet(null, stored)   // ein gerade gewähltes Bild nicht überschreiben
        }
    }

    /** Bild aus der Galerie übernehmen. Wirft, wenn es sich nicht lesen oder speichern lässt. */
    suspend fun set(uri: Uri) = withContext(Dispatchers.IO) {
        // ImageDecoder dreht Fotos schon richtig (EXIF).
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
            val w = info.size.width
            val h = info.size.height
            val side = min(SIDE, min(w, h))
            val scale = side.toDouble() / min(w, h)
            val tw = max(side, (w * scale).roundToInt())
            val th = max(side, (h * scale).roundToInt())
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetSize(tw, th)
            val left = (tw - side) / 2
            val top = (th - side) / 2
            decoder.crop = Rect(left, top, left + side, top + side)
        }
        val tmp = File(file.parentFile, file.name + ".tmp")
        val written = tmp.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        if (!written) throw IOException("Could not encode the profile photo")
        Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
        _image.value = bitmap.asImageBitmap()
    }

    fun remove() {
        file.delete()
        _image.value = null
    }

    private companion object {
        /** Kantenlänge in Pixeln, reicht für den größten Avatar (72 dp). */
        const val SIDE = 512
    }
}
