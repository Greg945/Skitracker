package com.greg.skitracker.features.map

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.LocalHospital
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Wc
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.R
import com.greg.skitracker.app.AppRouter
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.map.PlacePins
import com.greg.skitracker.core.map.PlaceSurroundings
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.PisteNumber
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.maplibre.android.maps.Style

/** Farbe des Schildchens auf der Karte und des Schalters dazu. */
val ResortPlace.Kind.color: Color
    get() = when (this) {
        ResortPlace.Kind.HUT -> AppColors.pine
        ResortPlace.Kind.TOILET -> AppColors.cobaltDeep
        ResortPlace.Kind.RESCUE -> AppColors.danger
    }

val ResortPlace.Kind.icon: ImageVector
    get() = when (this) {
        ResortPlace.Kind.HUT -> Icons.Filled.Restaurant
        ResortPlace.Kind.TOILET -> Icons.Filled.Wc
        ResortPlace.Kind.RESCUE -> Icons.Filled.LocalHospital
    }

/** Blatt für eine angetippte Hütte oder ein WC (wie `PlaceSheet.swift`): was es ist, hinführen und was daneben liegt. */
@Composable
fun PlaceDetailContent(place: ResortPlace, resort: Resort, modifier: Modifier = Modifier, onLeave: () -> Unit = {}) {
    val around by produceState<PlaceSurroundings?>(null, place.id) { value = withContext(Dispatchers.Default) { PlaceSurroundings.of(place, resort) } }
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(horizontal = Spacing.l, vertical = Spacing.s),
        verticalArrangement = Arrangement.spacedBy(Spacing.l),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Box(Modifier.size(52.dp).background(place.kind.color, RoundedCornerShape(16.dp)), contentAlignment = Alignment.Center) {
                Icon(place.kind.icon, null, tint = AppColors.onAccent, modifier = Modifier.size(26.dp))
            }
            Column {
                Text(place.title, style = AppText.title, color = AppColors.textPrimary, maxLines = 2)
                // Beim WC sagt es schon der Titel.
                if (place.kind == ResortPlace.Kind.HUT) Text("Hütte / Restaurant", color = AppColors.textSecondary, style = MaterialTheme.typography.bodyMedium)
            }
        }
        GuideButton("Hierhin navigieren", NavigationService.Goal.Point(place.point, place.title), onStart = onLeave)
        if (LocalContext.current.container.restaurants.containsKey(place.id)) {
            val nav = navigator
            SecondaryButton("Speisekarte und Infos", icon = Icons.Filled.Restaurant) { nav.push(Screen.Restaurant(place.id)) }
        }
        val piste = around?.piste
        val lift = around?.lift
        if (piste != null || lift != null) AppCard(padding = Spacing.m) {
            piste?.let { p -> Line("Nächste Piste") { PisteNumber(p.ref ?: "", p.difficulty) } }
            if (piste != null && lift != null) HorizontalDivider(color = AppColors.stroke)
            lift?.let { l -> Line("Nächster Lift") { Text(resort.titleForGroup(l.groupKey), fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1) } }
        }
    }
}

@Composable
private fun Line(title: String, value: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 40.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Text(title, Modifier.weight(1f), color = AppColors.textSecondary)
        value()
    }
}

/**
 * Führt zu einer Piste, einem Lift, einer Hütte oder einem WC. Los geht es am eigenen Standort, den der Knopf selbst holt
 * (höchstens 5 s). Ohne Standort im Skigebiet zeigt er die Route in der Navi. [onStart] läuft, sobald es dorthin oder
 * zur Karte geht (z. B. das Blatt schließen).
 */
@Composable
fun GuideButton(title: String, goal: NavigationService.Goal, modifier: Modifier = Modifier, onStart: () -> Unit = {}) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    val scope = rememberCoroutineScope()
    var planning by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        PrimaryButton(if (planning) "Plane …" else title, icon = Icons.Filled.Navigation, fill = AppColors.accent) {
            if (planning) return@PrimaryButton
            planning = true; problem = null
            scope.launch {
                try {
                    val start = currentLocation(context)?.takeIf { resort.manifest.contains(it) }
                    if (start == null) {
                        onStart(); nav.popTo { false }; c.router.guide(goal)
                    } else if (c.navigation.navigate(goal, start, resort)) {
                        onStart(); nav.popTo { false }
                        c.router.mapMode = AppRouter.MapMode.MAP; c.router.tab = AppTab.Today
                    } else problem = "Kein Weg gefunden, der offen ist und zu deinem Können passt."
                } finally { planning = false }
            }
        }
        problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary) }
    }
}

/** Runde Schildchen mit Symbol für die Karte. */
internal object PlaceImages {
    fun add(context: Context, style: Style) {
        for (kind in listOf(ResortPlace.Kind.HUT, ResortPlace.Kind.TOILET)) for (beside in listOf(false, true)) for (selected in listOf(false, true)) {
            style.addImage(PlacePins.imageName(kind, beside, selected), draw(context, kind, beside, selected))
        }
    }

    /** Bei [beside] ist links so viel leer, dass das Schildchen neben dem Ort steht. */
    private fun draw(context: Context, kind: ResortPlace.Kind, beside: Boolean, selected: Boolean): Bitmap {
        val metrics = context.resources.displayMetrics
        val k = metrics.density
        val d = PlacePins.DIAMETER.toFloat()
        val side = d + 12
        val shift = if (beside) PlacePins.SIDE_OFFSET.toFloat() else 0f
        val bitmap = Bitmap.createBitmap(((side + 2 * shift) * k).toInt(), (side * k).toInt(), Bitmap.Config.ARGB_8888)
        bitmap.density = metrics.densityDpi
        val canvas = Canvas(bitmap)
        canvas.scale(k, k)
        val x = side / 2 + 2 * shift
        val y = side / 2
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        fun circle(diameter: Float, color: Color) { paint.color = color.toArgb(); canvas.drawCircle(x, y, diameter / 2, paint) }
        if (selected) circle(d + 11, AppColors.ink)
        circle(d + if (selected) 5 else 3, Color.White)
        circle(d, kind.color)
        val icon = context.getDrawable(if (kind == ResortPlace.Kind.HUT) R.drawable.ic_place_hut else R.drawable.ic_place_toilet) ?: return bitmap
        val half = d * 0.3f
        canvas.save()
        canvas.translate(x - half, y - half)
        canvas.scale(half * 2 / 24, half * 2 / 24)
        icon.setBounds(0, 0, 24, 24)
        icon.draw(canvas)
        canvas.restore()
        return bitmap
    }
}

/** Kegel für die Blickrichtung: 70° breit, zeigt nach oben, die Spitze in der Bildmitte (dort sitzt der Standort-Punkt). */
/** Kompass der Karte im Stil der Knöpfe: weiße Scheibe mit Tinte-Rand, rote Nadel nach Norden. MapLibre dreht das Bild. */
internal object CompassImage {
    fun drawable(context: Context): android.graphics.drawable.Drawable {
        val d = context.resources.displayMetrics.density
        val size = 44 * d
        val bitmap = Bitmap.createBitmap(size.toInt(), size.toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val c = size / 2
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.color = AppColors.surface.toArgb()
        canvas.drawCircle(c, c, c - d, paint)
        fun needle(tip: Float, color: Color) {
            paint.color = color.toArgb()
            canvas.drawPath(android.graphics.Path().apply { moveTo(c, tip); lineTo(c + 5 * d, c); lineTo(c - 5 * d, c); close() }, paint)
        }
        needle(c - 13 * d, AppColors.danger)
        needle(c + 13 * d, AppColors.ink)
        paint.color = AppColors.outline.toArgb()
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 1.5f * d
        canvas.drawCircle(c, c, c - d, paint)
        return android.graphics.drawable.BitmapDrawable(context.resources, bitmap)
    }
}

internal object MeCone {
    const val RADIUS = 34f
    const val SWEEP = 70f
    const val COLOR = 0xFF1C7ED6

    fun bitmap(context: Context): Bitmap {
        val metrics = context.resources.displayMetrics
        val r = RADIUS * metrics.density
        val bitmap = Bitmap.createBitmap((2 * r).toInt(), (2 * r).toInt(), Bitmap.Config.ARGB_8888)
        bitmap.density = metrics.densityDpi
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val color = Color(COLOR)
        paint.shader = android.graphics.RadialGradient(r, r, r, color.copy(alpha = 0.6f).toArgb(), color.copy(alpha = 0f).toArgb(), android.graphics.Shader.TileMode.CLAMP)
        Canvas(bitmap).drawArc(0f, 0f, 2 * r, 2 * r, -90 - SWEEP / 2, SWEEP, true, paint)
        return bitmap
    }
}
