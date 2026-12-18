package com.greg.skitracker.features.season

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import com.greg.skitracker.R
import com.greg.skitracker.designsystem.PlaceholderScreen
import com.greg.skitracker.designsystem.SkitrackerTheme

/** Tab „Saison“. Gegenstück auf iOS: `Features/Season/`. Noch Platzhalter. */
@Composable
fun SeasonScreen() {
    PlaceholderScreen(stringResource(R.string.tab_season), stringResource(R.string.placeholder_season))
}

@Preview(showBackground = true)
@Composable
private fun SeasonScreenPreview() {
    SkitrackerTheme { SeasonScreen() }
}
