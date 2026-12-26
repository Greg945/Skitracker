package com.greg.skitracker.designsystem

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Farben „Plakat 1936“ (siehe docs/features/design-kobalt-violett.md), Werte 1:1 aus `ios/Skitracker/DesignSystem/Theme.swift`.
 * Die Namen stammen aus „Kobalt & Violett“ und bezeichnen Rollen.
 * - [cobalt] = Gletscherblau: Auswahl, gewählter Unter-Tab, Fortschritt.
 * - [violet] = Plakatrot: Hauptknopf, Abfahrten, kräftige Tafeln.
 * - [marker] = Eisblau: Markierungen, Bestwerte; nur als Füllung mit Tinte darauf, als Schrift [markerInk] (Tannengrün).
 * Flächen verlaufen leicht ([gradient], „Gletscherlicht“), Pistenfarben bleiben echt und einfarbig.
 * Regel wie auf iOS: keine festen Farben oder Größen in Screens, nur diese Tokens.
 */
object AppColors {
    // Hauptfarben
    val cobalt = Color(0xFF3F6F9E)
    val cobaltDeep = Color(0xFF2B5C8E)
    val cobaltSoft = Color(0xFFC2DDEE)
    val violet = Color(0xFFD42A34)
    val violetDeep = Color(0xFFA51A28)
    val violetSoft = Color(0xFFF7C9C6)
    // Kontrast
    val marker = Color(0xFFA9CBE0)
    val markerSoft = Color(0xFFBAD8EA)
    val markerInk = Color(0xFF1C5247)

    // Landschaft: Eishimmel, Gletscherberge, rote Sonne
    val skyHigh = Color(0xFF5F8FB8)
    val skyLow = Color(0xFFA9CBE0)
    val haze = Color(0xFFE6EFF5)
    val snow = Color.White
    val snowShade = Color(0xFFC5DCEA)
    val rockLight = Color(0xFF5F8FB8)
    val rock = Color(0xFF3F6F9E)
    val rockDark = Color(0xFF14284F)
    val farRange = Color(0xFF8FB3CF)
    val pine = Color(0xFF1C5247)
    val pineLight = Color(0xFF3B7466)
    val sun = violet
    /** Besonnte Pistenstücke auf Karte und Pistenplan: nicht rot, sonst sähen sie aus wie rote Pisten. */
    val sunMark = Color(0xFF7FB8DE)

    // Flächen
    val page = Color(0xFFE4F0F8)
    /** Farbfeld hinter dem Kopf jedes Haupt-Tabs und oben auf jeder Seite: Eishimmel. Schrift darauf immer Tinte. */
    val band = Color(0xFF93C1DF)
    val surface = Color.White
    val surfaceRaised = Color.White
    val field = Color(0xFFD8E8F3)
    val stroke = Color(0x1A14284F)
    /** Kräftiger Sticker-Rand. */
    val outline = Color(0xFF14284F)
    /** Harter Versatz-Schatten der Sticker. */
    val hardShadow = Color(0xFF14284F)

    // Text
    val textPrimary = Color(0xFF14284F)
    val textSecondary = Color(0xFF45567A)
    /** Nebensächliches, aber lesbar: mindestens 4,5 : 1 auf Weiß, Papier und [field]. */
    val textTertiary = Color(0xFF4A5A78)
    /** Hilfslinien und ruhige Flächen, nie Schrift (nur 2,9 : 1). */
    val quiet = Color(0xFF8FA3B8)
    val onInk = Color.White
    val onAccent = Color.White

    // Rollen
    val ink = Color(0xFF14284F)
    val accent = cobalt
    /** Akzent als kleine Schrift auf Weiß (Links, Werte). */
    val accentText = Color(0xFF2B5C8E)
    val run = violet
    val lift = Color(0xFF14284F)
    val pause = Color(0xFFA9CBE0)
    val queue = Color(0xFF5F8FB8)
    val walk = Color(0xFF1C5247)
    val success = Color(0xFF1F6B4B)
    val warning = Color(0xFFA51A28)
    val danger = Color(0xFFD42A34)
    /** Bestwerte als Schrift; als Fläche [marker]. */
    val record = markerInk

    // Pisten (echt)
    val pisteBlue = Color(0xFF2A6FDB)
    val pisteRed = Color(0xFFD92A2A)
    val pisteBlack = Color(0xFF1B1B1B)
    val pisteOrange = Color(0xFFE8890C)
    val pisteGrey = Color(0xFF7D7D7D)

    // Verläufe „Gletscherlicht“
    /** Die zwei Stufen einer Flächenfarbe. Schrift muss auf beiden lesbar sein; alle anderen Farben bleiben einfarbig. */
    fun shades(fill: Color): List<Color> = when (fill) {
        cobalt -> listOf(Color(0xFF2F5C93), Color(0xFF3B7AA1))
        violet -> listOf(Color(0xFFBE1F30), Color(0xFFD93A44))
        ink -> listOf(ink, Color(0xFF23406F))
        success -> listOf(success, Color(0xFF2A7D5E))
        warning -> listOf(warning, Color(0xFFB92B38))
        cobaltSoft -> listOf(Color(0xFFDDF1F4), Color(0xFFBCD8EE))
        violetSoft -> listOf(Color(0xFFFBDDE0), Color(0xFFF6C6C0))
        markerSoft -> listOf(Color(0xFFD3EBF1), markerSoft)
        marker -> listOf(Color(0xFFC6E3EE), Color(0xFF9CC3DE))
        field -> listOf(Color(0xFFE6F3F7), Color(0xFFD2E4F2))
        surface -> listOf(surface, Color(0xFFEEF8FA))
        page -> listOf(Color(0xFFF0F9FA), Color(0xFFDAE8F5))
        band -> listOf(Color(0xFF6FA6D2), Color(0xFFC3E5EC))
        else -> listOf(fill, fill)
    }

    /** Leichter Verlauf einer Flächenfarbe von links oben nach rechts unten. */
    fun gradient(fill: Color): Brush = shades(fill).let { if (it[0] == it[1]) SolidColor(fill) else Brush.linearGradient(it) }

    /** Himmel und Seiten verlaufen von oben nach unten. */
    fun sky(fill: Color): Brush = Brush.verticalGradient(shades(fill))

    /** Seitenhintergrund: blasses Eis, oben kräftiger Eishimmel. */
    val background: Brush = Brush.verticalGradient(
        0f to shades(band)[0], 0.13f to shades(band)[1], 0.2f to shades(page)[0], 1f to shades(page)[1],
    )

    /** Tafelfarben im Wechsel (Papier, Gletscherblau, Rot, Eis). */
    val fills = listOf(surface, cobaltSoft, violetSoft, markerSoft)
    fun fill(index: Int) = fills[((index % fills.size) + fills.size) % fills.size]

    /** Lesbare Schrift auf einer Füllung: weiß auf Gletscherblau, Rot und Tinte, sonst Tinte. */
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
