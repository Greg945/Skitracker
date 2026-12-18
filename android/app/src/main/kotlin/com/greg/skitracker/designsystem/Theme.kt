package com.greg.skitracker.designsystem

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

/**
 * Design „Pulverschnee“ (siehe docs/features/design-pulverschnee.md).
 * Werte 1:1 aus `ios/Skitracker/DesignSystem/Theme.swift`. Regel wie auf iOS:
 * keine festen Farben oder Größen in Screens, nur diese Tokens.
 */
object AppColors {
    // Landschaft
    val skyHigh = Color(0xFF98B9EE)
    val skyLow = Color(0xFFD3DEF8)
    val haze = Color(0xFFF1DAEA)
    val snow = Color.White
    val snowShade = Color(0xFFDCDEF6)
    val rockLight = Color(0xFFA9AEEE)
    val rock = Color(0xFF767CD9)
    val rockDark = Color(0xFF5157B8)

    // Flächen
    val page = Color(0xFFF3F4FB)
    val surface = Color.White.copy(alpha = 0.9f)
    val surfaceRaised = Color.White
    val field = Color(0xFFEEF0FA)

    // Text
    val textPrimary = Color(0xFF1F2347)
    val textSecondary = Color(0xFF5D6187)
    val textTertiary = Color(0xFF8F93B3)
    val onInk = Color.White

    // Bedeutung
    val ink = Color(0xFF1F2347)
    val accent = Color(0xFF6A55D9)
    val run = Color(0xFF3B6FE0)
    val lift = Color(0xFFDB4F94)
    val pause = Color(0xFF9AA0BF)
    val queue = Color(0xFFD9474F)
    val walk = Color(0xFF2E9E74)
    val success = Color(0xFF2E9E74)
    val warning = Color(0xFFB97511)
    val danger = Color(0xFFD23F4B)
    val record = Color(0xFFC27C0E)

    /** Verlauf nur für den Hauptknopf (Rosa → Violett). */
    val ctaGradient = listOf(Color(0xFFEE5E9C), Color(0xFFA25BE3))
}

object Spacing {
    val xxs = 2.dp; val xs = 4.dp; val s = 8.dp; val m = 12.dp
    val l = 16.dp; val xl = 24.dp; val xxl = 32.dp
}

object Radius {
    val s = 10.dp; val m = 14.dp; val l = 20.dp; val xl = 28.dp
}

/** App ist immer hell, wie auf iOS. */
@Composable
fun SkitrackerTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = AppColors.accent,
            onPrimary = AppColors.onInk,
            background = AppColors.page,
            onBackground = AppColors.textPrimary,
            surface = AppColors.page,
            onSurface = AppColors.textPrimary,
            onSurfaceVariant = AppColors.textSecondary,
            secondaryContainer = AppColors.field,
            error = AppColors.danger,
        ),
        content = content,
    )
}
