package com.greg.skitracker.features.coach

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.view.OrientationEventListener
import android.view.Surface
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.Preview
import androidx.camera.core.UseCaseGroup
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.camera.video.FallbackStrategy
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.coach.StartEstimator
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.infrastructure.CoachService
import kotlinx.coroutines.launch
import java.io.File
import java.util.UUID
import java.util.concurrent.Executor
import kotlin.math.roundToInt

private const val MAX_SECONDS = CoachService.MAX_SECONDS

/** Kamera für den Clip. Ohne Ton: Der hilft bei der Technik nicht, und Umstehende bleiben ungehört. */
@Composable
fun CoachFilmScreen(friendID: String?) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val owner = LocalLifecycleOwner.current
    val friend = remember(friendID) { c.crewLive.state.value.friends.firstOrNull { it.id == friendID } }
    var granted by remember { mutableStateOf(allowed(context, Manifest.permission.CAMERA)) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted = it }
    LaunchedEffect(Unit) { if (!granted) ask.launch(Manifest.permission.CAMERA); launch { c.coach.syncClock() } }

    var place by remember { mutableStateOf<GeoPoint?>(null) }
    LaunchedEffect(Unit) { locate(context) { place = it } }
    var problem by remember { mutableStateOf<String?>(null) }
    var recording by remember { mutableStateOf<Recording?>(null) }
    var seconds by remember { mutableDoubleStateOf(0.0) }
    val preview = remember { PreviewView(context).apply { scaleType = PreviewView.ScaleType.FIT_CENTER } }
    val capture = remember {
        VideoCapture.withOutput(
            Recorder.Builder()
                .setQualitySelector(QualitySelector.from(Quality.FHD, FallbackStrategy.lowerQualityOrHigherThan(Quality.HD)))
                // Eine Minute bleibt unter 70 MB und lässt sich noch gut verschicken
                .setTargetVideoEncodingBitRate(8_000_000).build(),
        )
    }

    // Die App steht immer hochkant; quer gefilmt soll das Video trotzdem richtig liegen.
    DisposableEffect(capture) {
        val listener = object : OrientationEventListener(context) {
            override fun onOrientationChanged(degrees: Int) {
                if (degrees == ORIENTATION_UNKNOWN || recording != null) return
                capture.targetRotation = when (degrees) { in 45..134 -> Surface.ROTATION_270; in 135..224 -> Surface.ROTATION_180; in 225..314 -> Surface.ROTATION_90; else -> Surface.ROTATION_0 }
            }
        }
        listener.enable()
        onDispose { listener.disable() }
    }
    val view = LocalView.current
    DisposableEffect(view) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
    DisposableEffect(Unit) { onDispose { recording?.stop() } }

    LaunchedEffect(granted) {
        if (!granted) return@LaunchedEffect
        val provider = runCatching { ProcessCameraProvider.awaitInstance(context) }.getOrElse { problem = "Die Kamera lässt sich nicht öffnen."; return@LaunchedEffect }
        try {
            val picture = Preview.Builder().build().also { it.surfaceProvider = preview.surfaceProvider }
            provider.unbindAll()
            val camera = provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, UseCaseGroup.Builder().addUseCase(picture).addUseCase(capture).build())
            attachZoom(preview, camera)
            kotlinx.coroutines.awaitCancellation()
        } catch (e: IllegalArgumentException) {
            problem = "Die Kamera lässt sich nicht öffnen."
        } finally {
            provider.unbindAll()
        }
    }

    fun toggle() {
        recording?.let { it.stop(); return }
        val id = UUID.randomUUID().toString()
        val file = File(context.cacheDir, "film-$id.mp4")
        val estimate = StartEstimator()
        seconds = 0.0
        problem = null
        val main: Executor = ContextCompat.getMainExecutor(context)
        // Direkt auf dem Thread der Kamera messen: Eine volle Warteschlange der Oberfläche würde die Startzeit verschieben.
        recording = capture.output.prepareRecording(context, FileOutputOptions.Builder(file).setDurationLimitMillis((MAX_SECONDS * 1000).toLong()).build())
            .start({ it.run() }) { event ->
                val now = System.currentTimeMillis() / 1000.0
                val length = event.recordingStats.recordedDurationNanos / 1e9
                if (event is VideoRecordEvent.Status) estimate.add(now, length)
                main.execute {
                    seconds = length
                    if (event is VideoRecordEvent.Finalize) {
                        recording = null
                        val start = estimate.start
                        val failed = event.hasError() && event.error != VideoRecordEvent.Finalize.ERROR_DURATION_LIMIT_REACHED && event.error != VideoRecordEvent.Finalize.ERROR_SOURCE_INACTIVE
                        if (failed || start == null || length < 1) { file.delete(); problem = if (failed) "Die Aufnahme ist fehlgeschlagen." else "Der Clip war zu kurz."; return@execute }
                        val at = place
                        c.scope.launch(kotlinx.coroutines.Dispatchers.IO) {
                            val saved = runCatching { c.coach.addRecording(id, file, start, length, at, friend?.id) }.isSuccess
                            main.execute {
                                if (!saved) problem = "Der Clip ließ sich nicht speichern. Ist genug Speicher frei?"
                                else if (nav.stack.lastOrNull() is Screen.CoachFilm) { nav.pop(); nav.push(Screen.CoachClip(id)) }
                            }
                        }
                    }
                }
            }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(friend?.let { "${it.name} filmen" } ?: "Jemanden filmen", onBack = { nav.pop() })
        if (!granted) {
            Column(Modifier.padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Note("Skitracker braucht die Kamera, um jemanden beim Fahren zu filmen. Wenn Android nicht mehr fragt, erlaube sie in den App-Einstellungen.")
                PrimaryButton("Kamera erlauben", icon = Icons.Filled.Videocam) { ask.launch(Manifest.permission.CAMERA) }
            }
            return@Column
        }
        problem?.let { Box(Modifier.padding(horizontal = Spacing.l, vertical = Spacing.s)) { Banner(it) } }
        Box(Modifier.weight(1f).background(Color.Black)) {
            AndroidView({ preview }, Modifier.fillMaxSize())
            Text(
                if (recording != null) "${seconds.toInt()} von ${MAX_SECONDS.roundToInt()} s" else "Vorher fragen. Zum Zoomen zwei Finger, Fahrer groß ins Bild.",
                Modifier.align(Alignment.TopCenter).padding(Spacing.m).background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(12.dp)).padding(horizontal = Spacing.m, vertical = Spacing.s),
                style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Color.White,
            )
            Box(
                Modifier.align(Alignment.BottomCenter).padding(Spacing.xl).size(76.dp).border(4.dp, Color.White, CircleShape).padding(9.dp)
                    .clip(if (recording != null) RoundedCornerShape(14.dp) else CircleShape).background(AppColors.danger)
                    .clickable { toggle() }.semantics { contentDescription = if (recording != null) "Aufnahme beenden" else "Aufnahme starten" },
            )
        }
    }
}

/** Mit zwei Fingern zoomen. */
@SuppressLint("ClickableViewAccessibility")
private fun attachZoom(view: PreviewView, camera: androidx.camera.core.Camera) {
    val detector = android.view.ScaleGestureDetector(
        view.context,
        object : android.view.ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(d: android.view.ScaleGestureDetector): Boolean {
                val z = camera.cameraInfo.zoomState.value ?: return false
                camera.cameraControl.setZoomRatio((z.zoomRatio * d.scaleFactor).coerceIn(z.minZoomRatio, z.maxZoomRatio))
                return true
            }
        },
    )
    view.setOnTouchListener { _, e -> detector.onTouchEvent(e); true }
}

private fun allowed(context: Context, permission: String) = ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

/** Wo die Kamera steht: laufender Skitag, sonst ein einzelner Standort. Ohne Erlaubnis bleibt das Feld leer. */
@SuppressLint("MissingPermission")
private fun locate(context: Context, found: (GeoPoint) -> Unit) {
    val now = System.currentTimeMillis() / 1000.0
    context.container.tracking.latestLocation()?.first?.takeIf { now - it.timestamp < 30 }?.let { found(it.coordinate) }
    if (!allowed(context, Manifest.permission.ACCESS_FINE_LOCATION)) return
    val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    runCatching {
        LocationManagerCompat.getCurrentLocation(manager, LocationManager.GPS_PROVIDER, null as android.os.CancellationSignal?, ContextCompat.getMainExecutor(context)) { l: Location? ->
            if (l != null && l.accuracy <= 30) found(GeoPoint(l.latitude, l.longitude))
        }
    }
}
