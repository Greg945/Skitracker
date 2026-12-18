package com.greg.skitracker.features.today

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import com.greg.skitracker.R
import com.greg.skitracker.designsystem.PlaceholderScreen
import com.greg.skitracker.designsystem.SkitrackerTheme

/** Tab „Heute“. Gegenstück auf iOS: `Features/Today/`. Noch Platzhalter. */
@Composable
fun TodayScreen() {
    PlaceholderScreen(stringResource(R.string.tab_today), stringResource(R.string.placeholder_today))
}

@Preview(showBackground = true)
@Composable
private fun TodayScreenPreview() {
    SkitrackerTheme { TodayScreen() }
}
