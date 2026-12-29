package com.greg.skitracker.infrastructure

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.text.SpannableString
import android.text.Spanned
import android.text.style.AbsoluteSizeSpan
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.OverlaySettings
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.greg.skitracker.core.coach.HeliumException
import com.greg.skitracker.core.coach.RideData
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.abs
import kotlin.math.max

/** Macht aus Clip und Messwerten das, was Gemini bekommt: Video mit Datenleiste und ein Diagramm. */
@OptIn(UnstableApi::class)
object CoachVideo {
    private const val SHORT_SIDE = 720

    /** Schreibt [video] mit Datenleiste und ohne Ton nach [target]. */
    suspend fun prepare(context: Context, video: File, data: RideData, target: File) = withContext(Dispatchers.Main) {
        target.delete()
        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(video)))
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), listOf(Presentation.createForShortSide(SHORT_SIDE), OverlayEffect(listOf(Bar(data))))))
            .build()
        export(context, item, target)
    }

    /** Fremdes Video übernehmen: ohne Ton, höchstens [maxSeconds]. Das Bild bleibt, wie es ist. Liefert die Länge in s. */
    suspend fun import(context: Context, source: Uri, target: File, maxSeconds: Double): Double {
        withContext(Dispatchers.Main) {
            target.delete()
            val clip = MediaItem.ClippingConfiguration.Builder().setEndPositionMs((maxSeconds * 1000).toLong()).build()
            export(context, EditedMediaItem.Builder(MediaItem.Builder().setUri(source).setClippingConfiguration(clip).build()).setRemoveAudio(true).build(), target)
        }
        return withContext(Dispatchers.IO) {
            val reader = MediaMetadataRetriever()
            try { reader.setDataSource(target.path); (reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0) / 1000.0 } finally { reader.release() }
        }
    }

    /** Kleinere Fassung fürs Verschicken: 720p, H.264, 5 Mbit/s. Eine Minute hat dann etwa 37 MB. */
    suspend fun shrink(context: Context, video: File, target: File) = withContext(Dispatchers.Main) {
        target.delete()
        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(video)))
            .setRemoveAudio(true)
            .setEffects(Effects(emptyList(), listOf(Presentation.createForShortSide(SHORT_SIDE))))
            .build()
        val encoder = DefaultEncoderFactory.Builder(context).setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(5_000_000).build()).build()
        export(context, item, target) { setVideoMimeType(MimeTypes.VIDEO_H264).setEncoderFactory(encoder) }
    }

    /** HDR-Videos anderer Kameras werden dabei zu normalen Farben, sonst passt die Leiste nicht dazu. */
    private suspend fun export(context: Context, item: EditedMediaItem, target: File, setup: Transformer.Builder.() -> Unit = {}) {
        val hdr = if (item.effects.videoEffects.isEmpty()) Composition.HDR_MODE_KEEP_HDR else Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL
        val composition = Composition.Builder(EditedMediaItemSequence.Builder(item).build()).setHdrMode(hdr).build()
        suspendCancellableCoroutine { next ->
            val transformer = Transformer.Builder(context).apply(setup).addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) { if (next.isActive) next.resume(Unit) }
                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    if (next.isActive) next.resumeWithException(HeliumException("Das Video ließ sich nicht vorbereiten (${exportException.errorCodeName})."))
                }
            }).build()
            transformer.start(composition, target.path)
            next.invokeOnCancellation { android.os.Handler(android.os.Looper.getMainLooper()).post { transformer.cancel() } }
        }
    }

    private class Bar(private val data: RideData) : TextOverlay() {
        private val settings = StaticOverlaySettings.Builder().setBackgroundFrameAnchor(0f, -0.97f).setOverlayFrameAnchor(0f, -1f).build()

        override fun getText(presentationTimeUs: Long): SpannableString {
            val text = " ${data.bar(presentationTimeUs / 1e6)} "
            return SpannableString(text).apply {
                setSpan(AbsoluteSizeSpan(26), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                setSpan(ForegroundColorSpan(Color.WHITE), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                setSpan(BackgroundColorSpan(Color.BLACK), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }

        override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings = settings
    }

    /** Tempo und Kurvenlage über die Zeit, mit nummerierten Schwüngen. null ohne Messwerte. */
    fun chart(data: RideData, duration: Double): Bitmap? {
        if (data.points.size < 2 || duration <= 0) return null
        val w = 1200; val h = 640; val left = 90f; val right = w - 20f
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bitmap).apply { drawColor(Color.WHITE) }
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(20, 40, 79); textSize = 24f }
        val grid = Paint().apply { color = Color.rgb(210, 220, 230); strokeWidth = 1f }
        fun x(t: Double) = left + (t / duration).toFloat() * (right - left)
        val hasLean = data.points.any { it.lean != null }
        val speedTop = 50f; val speedBottom = if (hasLean) 290f else 590f
        // Schwünge als Streifen
        for (t in data.turns) {
            val a = x(max(0.0, t.start)); val b = x(minOf(duration, t.end))
            c.drawRect(a, speedTop, b, 590f, Paint().apply { color = if (t.left) Color.rgb(226, 238, 246) else Color.rgb(252, 236, 232) })
            text.textAlign = Paint.Align.CENTER
            c.drawText("${t.number}", (a + b) / 2, 36f, text)
        }
        text.textAlign = Paint.Align.LEFT
        val step = if (duration > 30) 5 else if (duration > 12) 2 else 1
        for (s in 0..duration.toInt() step step) { c.drawLine(x(s.toDouble()), speedTop, x(s.toDouble()), 590f, grid); c.drawText("$s s", x(s.toDouble()) + 3, 620f, text) }
        val visible = data.points.filter { it.t in 0.0..duration }
        fun curve(top: Float, bottom: Float, low: Double, high: Double, color: Int, name: String, value: (com.greg.skitracker.core.coach.RidePoint) -> Double?) {
            fun y(v: Double) = bottom - ((v - low) / (high - low)).toFloat() * (bottom - top)
            for (mark in listOf(low, (low + high) / 2, high)) { c.drawLine(left, y(mark), right, y(mark), grid); c.drawText("${mark.toInt()}", 8f, y(mark) + 8, text) }
            val path = Path(); var pen = false
            for (p in visible) { val v = value(p); if (v == null) { pen = false; continue }; if (pen) path.lineTo(x(p.t), y(v)) else path.moveTo(x(p.t), y(v)); pen = true }
            c.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color; style = Paint.Style.STROKE; strokeWidth = 4f })
            c.drawText(name, left + 8, top + 24, Paint(text).apply { this.color = color; isFakeBoldText = true })
        }
        val fastest = Math.ceil(max(20.0, visible.maxOfOrNull { it.speed } ?: 20.0) / 20) * 20
        curve(speedTop, speedBottom, 0.0, fastest, Color.rgb(43, 92, 142), "Tempo km/h") { it.speed }
        if (hasLean) {
            val steepest = Math.ceil(max(30.0, visible.maxOfOrNull { abs(it.lean ?: 0.0) } ?: 30.0) / 10) * 10
            curve(330f, 590f, -steepest, steepest, Color.rgb(212, 42, 52), "Kurvenlage Grad (+ links, − rechts)") { it.lean }
        }
        return bitmap
    }

    fun png(bitmap: Bitmap): ByteArray = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
}
