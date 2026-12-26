package com.greg.skitracker.features.element

import android.annotation.SuppressLint
import android.content.Intent
import android.graphics.Color as AndroidColor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material.icons.filled.VideocamOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.greg.skitracker.core.domain.PisteVideo
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.sticker

private enum class ClipPhase { LOADING, PLAYING, FINISHED, OFFLINE, UNAVAILABLE }

/**
 * Karte „Video der Piste“ im Pisten-Detail (wie `PisteVideoCard.swift`). Lädt erst beim Antippen etwas aus dem Netz
 * und hält am Ende der Piste an. Verlässt die Karte den Bildschirm, wird der Player abgebaut.
 */
@Composable
fun PisteVideoCard(video: PisteVideo, heading: String = "Video der Piste", label: String = "Piste ${video.ref}", note: String? = null) {
    val context = LocalContext.current
    var isOpen by remember(video) { mutableStateOf(false) }
    var phase by remember(video) { mutableStateOf(ClipPhase.LOADING) }
    var replays by remember(video) { mutableIntStateOf(0) }
    fun open() { phase = ClipPhase.LOADING; isOpen = true }
    DisposableEffect(video) { onDispose { isOpen = false } }

    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            SectionTitle(heading, Modifier.weight(1f, fill = false))
            if (video.coverage == PisteVideo.Coverage.PARTIAL) StickerChip("Teilstück")
            note?.let { StickerChip(it, fill = AppColors.cobaltSoft) }
        }
        Box(
            Modifier.fillMaxWidth().padding(top = Spacing.s).aspectRatio(16f / 9f).clip(RoundedCornerShape(Radius.m)),
            contentAlignment = Alignment.Center,
        ) {
            when {
                !isOpen -> Box(
                    Modifier.fillMaxSize().background(AppColors.cobalt).pressable { open() },
                    contentAlignment = Alignment.Center,
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Box(Modifier.size(68.dp).sticker(CircleShape, AppColors.marker), contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.PlayArrow, "$heading abspielen: $label", Modifier.size(36.dp), tint = AppColors.ink)
                        }
                        Text(
                            // Eigene Titel sind oft lang: Dann steht die Dauer in ihrer eigenen Zeile.
                            listOfNotNull(label, video.duration?.let(Format::duration)).joinToString(if (label.length > 20) "\n" else " · "),
                            Modifier.padding(horizontal = Spacing.m), textAlign = TextAlign.Center,
                            style = AppText.headline, color = androidx.compose.ui.graphics.Color.White,
                        )
                    }
                }
                phase == ClipPhase.OFFLINE -> Problem("Video braucht Internet", Icons.Filled.WifiOff) { open() }
                phase == ClipPhase.UNAVAILABLE -> Problem("Video lässt sich hier nicht abspielen", Icons.Filled.VideocamOff) { open() }
                else -> {
                    ClipPlayer(video, replays) { phase = it }
                    if (phase == ClipPhase.LOADING) CircularProgressIndicator(Modifier.size(28.dp), color = androidx.compose.ui.graphics.Color.White, strokeWidth = 2.dp)
                }
            }
        }
        Text(
            "${video.channel} · YouTube", Modifier.padding(top = Spacing.s),
            fontSize = 13.sp, color = AppColors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (isOpen && (phase == ClipPhase.PLAYING || phase == ClipPhase.FINISHED)) {
                TextButton(onClick = { replays++ }) {
                    Icon(Icons.Filled.Replay, null, Modifier.size(18.dp), tint = AppColors.cobalt)
                    Text(" Nochmal", color = AppColors.cobalt, style = AppText.headline, fontSize = 15.sp)
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = {
                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(video.watchURL)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            }) {
                Icon(Icons.AutoMirrored.Filled.OpenInNew, null, Modifier.size(18.dp), tint = AppColors.cobalt)
                Text(" In YouTube öffnen", color = AppColors.cobalt, style = AppText.headline, fontSize = 15.sp)
            }
        }
    }
}

@Composable
private fun Problem(text: String, icon: ImageVector, retry: () -> Unit) {
    Box(Modifier.fillMaxSize().background(AppColors.violetSoft).padding(Spacing.m), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Icon(icon, null, Modifier.size(28.dp), tint = AppColors.textPrimary)
            Text(text, style = AppText.headline, color = AppColors.textPrimary, textAlign = TextAlign.Center)
            TextButton(onClick = retry) { Text("Erneut versuchen", color = AppColors.cobalt, style = AppText.headline, fontSize = 15.sp) }
        }
    }
}

/**
 * Offizieller YouTube-Player in einer WebView. YouTube verlangt von Apps einen Referrer aus der App-ID, sonst kommt
 * Fehler 153: die Seite wird deshalb mit `https://<paket-id>` als Basis geladen (wie die `baseURL` auf iOS).
 * Keine Cookies oder Verläufe behalten: beim Abbau wird alles geleert.
 */
@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun ClipPlayer(video: PisteVideo, replays: Int, onPhase: (ClipPhase) -> Unit) {
    val origin = "https://" + LocalContext.current.packageName.lowercase()
    val main = remember { Handler(Looper.getMainLooper()) }
    var lastReplays by remember { mutableIntStateOf(replays) }
    AndroidView(
        modifier = Modifier.fillMaxSize(),
        factory = { ctx ->
            WebView(ctx).apply {
                // AndroidView setzt sonst WRAP_CONTENT: dann richtet die WebView die Seitenhöhe am Inhalt aus,
                // `height:100%` wird 0 und man hört das Video nur (iframe 0 px hoch).
                layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                setBackgroundColor(AndroidColor.BLACK)
                settings.javaScriptEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                settings.domStorageEnabled = true
                isVerticalScrollBarEnabled = false
                isHorizontalScrollBarEnabled = false
                webChromeClient = WebChromeClient()
                webViewClient = object : WebViewClient() {
                    // Links aus dem Player (z. B. YouTube-Logo) außerhalb der App öffnen
                    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                        if (!request.isForMainFrame || !request.hasGesture()) return false
                        val url = request.url
                        if (url.scheme == "https") runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, url).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                        return true
                    }
                }
                addJavascriptInterface(object {
                    @JavascriptInterface
                    fun post(message: String) {
                        val p = when (message) {
                            "playing" -> ClipPhase.PLAYING
                            "finished" -> ClipPhase.FINISHED
                            "offline" -> ClipPhase.OFFLINE
                            "unavailable" -> ClipPhase.UNAVAILABLE
                            else -> null
                        } ?: return
                        main.post { onPhase(p) }
                    }
                }, "Clip")
                loadDataWithBaseURL(origin, video.playerHtml(origin), "text/html", "utf-8", null)
            }
        },
        update = { view ->
            if (replays != lastReplays) {
                lastReplays = replays
                view.evaluateJavascript("replay()", null)
            }
        },
        onRelease = { view ->
            view.stopLoading()
            view.loadUrl("about:blank")
            view.clearHistory()
            view.clearCache(true)
            view.removeJavascriptInterface("Clip")
            view.destroy()
        },
    )
}
