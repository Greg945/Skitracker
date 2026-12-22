package com.greg.skitracker.features.crew

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import com.greg.skitracker.app.container
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.map.FriendPin
import com.greg.skitracker.designsystem.Format

/** Freunde, die gerade am Berg sind (heute nur der Beispielfreund Alex), als Kartennadeln. */
@Composable
fun rememberFriendPins(): List<FriendPin> {
    val c = LocalContext.current.container
    val crew by c.crew.state.collectAsState()
    val demo by c.crew.demoPosition.collectAsState()
    val p = demo ?: return emptyList()
    if (!crew.showDemoFriend) return emptyList()
    val detail = if (p.onLift) "im Lift ${p.title}" else "${p.title} · ${Format.speed(p.speed)}"
    return listOf(FriendPin(DemoFriend.DEMO_ID, "A", "Alex", p.point, "#7A5CFF", detail))
}
