package com.greg.skitracker.features.crew

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import com.greg.skitracker.app.container
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.map.FriendPin
import com.greg.skitracker.designsystem.Format

/**
 * Alle Freunde mit bekannter Position, auch der Beispielfreund.
 * [onMountain]: nur, wer gerade wirklich im Skigebiet ist (nicht daheim, nicht von heute früh).
 */
/** Kennung des Treffpunkts unter den Pins. */
const val MEET_ID = "crew-meet"

@Composable
fun rememberFriendPins(onMountain: Boolean = false): List<FriendPin> {
    val c = LocalContext.current.container
    val crew by c.crew.state.collectAsState()
    val live by c.crewLive.state.collectAsState()
    val demo by c.crew.demoPosition.collectAsState()
    return buildList {
        for (f in live.friends) {
            val p = f.shownPosition(live.clock) ?: continue
            if (onMountain && ((f.age(live.clock) ?: 0.0) >= 15 * 60 || c.defaultResort?.manifest?.contains(p.point) != true)) continue
            add(FriendPin(f.id, f.initial, f.name, p.point, f.color, f.statusText(live.clock)))
        }
        if (!onMountain) live.meetingPoint?.let { m ->
            val p = m.point ?: return@let
            val at = m.at?.let { " um ${Format.time(it)}" } ?: ""
            add(FriendPin(MEET_ID, "⚑", m.title.ifBlank { "Treffpunkt" }, p, "#14284F", "Treffpunkt$at"))
        }
        demo?.takeIf { c.crew.showsDemo(live.hasFriends) }?.let { p ->
            val detail = if (p.onLift) "im Lift ${p.title}" else "${p.title} · ${Format.speed(p.speed)}"
            add(FriendPin(DemoFriend.DEMO_ID, "A", "Alex", p.point, "#7A5CFF", detail))
        }
    }
}
