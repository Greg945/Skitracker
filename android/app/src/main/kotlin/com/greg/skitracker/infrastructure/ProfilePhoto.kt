package com.greg.skitracker.infrastructure

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.net.Uri
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.greg.skitracker.core.crew.SharedPhoto
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Eigenes Profilbild: quadratisch zugeschnitten und verkleinert in [file]. [forFriends] geht verschlüsselt an die Freunde. */
class ProfilePhoto(private val context: Context, private val file: File, scope: CoroutineScope) {
    private val _image = MutableStateFlow<ImageBitmap?>(null)
    val image: StateFlow<ImageBitmap?> = _image.asStateFlow()
    /** Bild gewählt oder entfernt. */
    var onChanged: (() -> Unit)? = null
    private var shared: SharedPhoto? = null
    private var sharedReady = false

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
        synchronized(this@ProfilePhoto) {
            Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
            sharedReady = false
        }
        _image.value = bitmap.asImageBitmap()
        onChanged?.invoke()
        Unit
    }

    fun remove() {
        synchronized(this) { file.delete(); sharedReady = false }
        _image.value = null
        onChanged?.invoke()
    }

    /** Kleine Fassung für die Freunde, einmal gerechnet und gemerkt. Liest die Datei, nicht auf dem Hauptthread aufrufen. */
    @Synchronized
    fun forFriends(): SharedPhoto? {
        if (!sharedReady) {
            shared = if (file.exists()) BitmapFactory.decodeFile(file.absolutePath)?.let(::small)?.let(::SharedPhoto) else null
            sharedReady = true
        }
        return shared
    }

    private fun small(bitmap: Bitmap): ByteArray? {
        val side = min(SharedPhoto.SIDE, min(bitmap.width, bitmap.height))
        val scaled = Bitmap.createScaledBitmap(bitmap, side, side, true)
        return listOf(85, 70, 50, 30).firstNotNullOfOrNull { quality ->
            ByteArrayOutputStream().also { scaled.compress(Bitmap.CompressFormat.JPEG, quality, it) }.toByteArray().takeIf { it.size <= SharedPhoto.MAX_BYTES }
        }
    }

    companion object {
        /** Kantenlänge in Pixeln, reicht für den größten Avatar (72 dp). */
        private const val SIDE = 512

        /** Bild eines Freunds. Es kommt von einem anderen Handy, deshalb nichts Großes auspacken. */
        fun decode(file: File): ImageBitmap? {
            val jpeg = runCatching { file.readBytes() }.getOrNull() ?: return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, bounds)
            if (bounds.outWidth !in 1..1024 || bounds.outHeight !in 1..1024) return null
            return BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)?.asImageBitmap()
        }
    }
}
