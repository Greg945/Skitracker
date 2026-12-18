package com.greg.skitracker.app

import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.vector.ImageVector
import com.greg.skitracker.R
import com.greg.skitracker.features.mountain.MountainScreen
import com.greg.skitracker.features.season.SeasonScreen
import com.greg.skitracker.features.today.TodayScreen

/**
 * Register aller Tabs, wie `ios/Skitracker/App/AppTab.swift`.
 * Neuer Bildschirm = neuer Fall hier + Paket unter `features/`.
 */
enum class AppTab(@StringRes val title: Int, val icon: ImageVector) {
    Today(R.string.tab_today, Icons.Filled.DownhillSkiing),
    Mountain(R.string.tab_mountain, Icons.Filled.Landscape),
    Season(R.string.tab_season, Icons.Filled.CalendarMonth);

    @Composable
    fun Content() = when (this) {
        Today -> TodayScreen()
        Mountain -> MountainScreen()
        Season -> SeasonScreen()
    }
}
