package com.greg.skitracker.features.mountain

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import com.greg.skitracker.R
import com.greg.skitracker.designsystem.PlaceholderScreen
import com.greg.skitracker.designsystem.SkitrackerTheme

/** Tab „Berg“. Gegenstück auf iOS: `Features/Mountain/`. Noch Platzhalter. */
@Composable
fun MountainScreen() {
    PlaceholderScreen(stringResource(R.string.tab_mountain), stringResource(R.string.placeholder_mountain))
}

@Preview(showBackground = true)
@Composable
private fun MountainScreenPreview() {
    SkitrackerTheme { MountainScreen() }
}
