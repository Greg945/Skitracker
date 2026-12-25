package com.greg.skitracker.designsystem

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Design „Kobalt & Violett“ (siehe docs/features/design-kobalt-violett.md), Werte 1:1 aus
 * `ios/Skitracker/DesignSystem/Theme.swift`. Skizzenbuch am Berg: zwei Hauptfarben, eine Kontrastfarbe, Papier und Tinte.
 * - Kobalt: Hauptknopf, Auswahl, gewählter Unter-Tab, Fortschritt.
 * - Violett: Abfahrten, zweite Tafelfarbe.
 * - Marker (Gletscher-Mint): nur als Füllung mit Tinte darauf; als Schrift [markerInk].
 * Regel wie auf iOS: keine festen Farben oder Größen in Screens, nur diese Tokens.
 */
object AppColors {
    // Hauptfarben
    val cobalt = Color(0xFF3A5BF0)
    val cobaltDeep = Color(0xFF2540C8)
    val cobaltSoft = Color(0xFFDDE3FF)
    val violet = Color(0xFF7B4DFF)
    val violetDeep = Color(0xFF5A2FD6)
    val violetSoft = Color(0xFFEAE1FF)
    // Kontrast
    val marker = Color(0xFF3EE0A8)
    val markerSoft = Color(0xFFC9F7E6)
    val markerInk = Color(0xFF0E7A57)

    // Landschaft: violetter Himmel, Kobalt-Berge, Mint-Sonne
    val skyHigh = Color(0xFF8A6BFF)
    val skyLow = Color(0xFFC8B9FF)
    val haze = Color(0xFFEFEAFF)
    val snow = Color.White
    val snowShade = Color(0xFFD6DDFF)
    val rockLight = Color(0xFF5F7BFF)
    val rock = Color(0xFF3A5BF0)
    val rockDark = Color(0xFF2238B0)
    val farRange = Color(0xFFA996FF)
    val pine = Color(0xFF14182E)
    val sun = marker

    // Flächen
    val page = Color(0xFFF7F6FF)
    val surface = Color.White
    val surfaceRaised = Color.White
    val field = Color(0xFFEFEDFF)
    val stroke = Color(0x1A14182E)
    /** Kräftiger Sticker-Rand. */
    val outline = Color(0xFF14182E)
    /** Harter Versatz-Schatten der Sticker. */
    val hardShadow = Color(0xFF14182E)

    // Text
    val textPrimary = Color(0xFF14182E)
    val textSecondary = Color(0xFF555A72)
    /** Nebensächliches, aber lesbar: mindestens 4,5 : 1 auf Weiß, Papier und [field]. */
    val textTertiary = Color(0xFF666B83)
    /** Hilfslinien und ruhige Flächen, nie Schrift (nur 2,9 : 1). */
    val quiet = Color(0xFF9398AD)
    val onInk = Color.White
    val onAccent = Color.White

    // Rollen
    val ink = Color(0xFF14182E)
    val accent = cobalt
    /** Akzent als kleine Schrift auf Weiß (Links, Werte). */
    val accentText = Color(0xFF2B45D6)
    val run = violet
    val lift = Color(0xFF14182E)
    val pause = Color(0xFFB3B7C7)
    val queue = Color(0xFFD9363E)
    val walk = Color(0xFF2E8A57)
    val success = Color(0xFF267A4B)
    val warning = Color(0xFF9A2F7A)
    val danger = Color(0xFFD9363E)
    /** Bestwerte als Schrift; als Fläche [marker]. */
    val record = markerInk

    // Pisten (echt)
    val pisteBlue = Color(0xFF2A6FDB)
    val pisteRed = Color(0xFFD92A2A)
    val pisteBlack = Color(0xFF1B1B1B)
    val pisteOrange = Color(0xFFE8890C)
    val pisteGrey = Color(0xFF7D7D7D)

    /** Hauptknopf: Kobalt, leicht nach Tief verlaufend. */
    val ctaGradient = listOf(cobalt, cobaltDeep)

    /** Tafelfarben im Wechsel (Papier, Kobalt, Violett, Mint). */
    val fills = listOf(surface, cobaltSoft, violetSoft, markerSoft)
    fun fill(index: Int) = fills[((index % fills.size) + fills.size) % fills.size]

    /** Lesbare Schrift auf einer Füllung: weiß auf Kobalt, Violett und Tinte, sonst Tinte. */
    fun onFill(fill: Color) = if (fill in listOf(cobalt, cobaltDeep, violet, violetDeep, ink, pisteBlue, pisteRed, pisteBlack)) Color.White else textPrimary
}

object Spacing {
    val xxs = 2.dp; val xs = 4.dp; val s = 8.dp; val m = 12.dp
    val l = 16.dp; val xl = 24.dp; val xxl = 32.dp
}

object Radius {
    val s = 12.dp; val m = 16.dp; val l = 22.dp; val xl = 30.dp
}

/** Sticker-Maße: Randstärke und Versatz des harten Schattens. */
object Sticker {
    val border = 1.5.dp
    val offset = 3.dp
}

/** Textstile wie `AppTextStyle` auf iOS (SF Pro breit → Systemschrift, Black/Bold). */
object AppText {
    val speed = TextStyle(fontSize = 84.sp, fontWeight = FontWeight.Black, letterSpacing = (-2).sp)
    val hero = TextStyle(fontSize = 56.sp, fontWeight = FontWeight.Black, letterSpacing = (-1.5).sp)
    val display = TextStyle(fontSize = 32.sp, fontWeight = FontWeight.Black, letterSpacing = (-0.5).sp)
    val metric = TextStyle(fontSize = 28.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.5).sp)
    val metricSmall = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.Bold)
    val title = TextStyle(fontSize = 22.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp)
    val headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.Bold)
    /** Kleines Etikett über einem Wert: normale Schreibung, halbfett. */
    val eyebrow = TextStyle(fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    val unit = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
}

/** App ist immer hell, wie auf iOS. */
@Composable
fun SkitrackerTheme(content: @Composable () -> Unit) {
    val base = Typography()
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = AppColors.cobalt,
            onPrimary = AppColors.onAccent,
            secondary = AppColors.violet,
            onSecondary = Color.White,
            tertiary = AppColors.marker,
            background = AppColors.page,
            onBackground = AppColors.textPrimary,
            surface = AppColors.page,
            onSurface = AppColors.textPrimary,
            onSurfaceVariant = AppColors.textSecondary,
            surfaceContainer = AppColors.surface,
            secondaryContainer = AppColors.cobaltSoft,
            onSecondaryContainer = AppColors.textPrimary,
            outline = AppColors.outline,
            error = AppColors.danger,
        ),
        typography = base.copy(
            titleLarge = base.titleLarge.copy(fontWeight = FontWeight.Black),
            titleMedium = base.titleMedium.copy(fontWeight = FontWeight.Bold),
            titleSmall = base.titleSmall.copy(fontWeight = FontWeight.Bold),
            headlineMedium = base.headlineMedium.copy(fontWeight = FontWeight.Black),
            headlineSmall = base.headlineSmall.copy(fontWeight = FontWeight.Black),
        ),
        content = content,
    )
}
