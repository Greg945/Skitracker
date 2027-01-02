package com.greg.skitracker.features.today

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Construction
import androidx.compose.material.icons.filled.School
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.Watch
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.LinkRow
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.designsystem.sticker

/** Neben „Skitag starten“ bzw. „Skitag beenden“: öffnet [ToolsScreen]. */
@Composable
internal fun ToolsButton() {
    val nav = navigator
    Column(
        Modifier.padding(end = Sticker.offset, bottom = Sticker.offset).size(56.dp).sticker(CircleShape, AppColors.surface).clip(CircleShape)
            .clickable(role = Role.Button) { nav.push(Screen.Tools) },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        Icon(Icons.Filled.Construction, null, Modifier.size(20.dp), tint = AppColors.textPrimary)
        Text("Tools", fontSize = 11.sp, lineHeight = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
    }
}

/** Heute → „Tools“: was man rund ums Fahren benutzt, aber nichts mit dem Skigebiet zu tun hat. */
@Composable
fun ToolsScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val source by c.settings.source.collectAsState()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Tools", onBack = { nav.pop() })
        PageScroll {
            AppCard(padding = Spacing.m) {
                LinkRow("Snowboard lernen", Icons.Filled.School) { nav.push(Screen.LearnSnowboard) }
                HorizontalDivider(color = AppColors.stroke)
                LinkRow("KI-Technikanalyse", Icons.Filled.Videocam) { nav.push(Screen.Coach) }
                HorizontalDivider(color = AppColors.stroke)
                val mode = if (source.bandTest) "Sensor am Bein" else if (source.bandDisplay) "Anzeige am Handgelenk" else "Aus"
                LinkRow("Huawei Band", Icons.Filled.Watch, mode) { nav.push(Screen.Band) }
            }
        }
    }
}
