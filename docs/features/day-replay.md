# Tag abspielen

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2

## Was es tut
Spielt einen gespeicherten Skitag im Zeitraffer auf der Karte ab.

## Verhalten
- Marker auf der Karte, Uhrzeit, Tempo, Höhe, aktuelle Piste/Lift, Schieberegler, Tempo 60–900×.
- Seit iOS 4.14 (Android 4.14): Pausen laufen zehnmal so schnell, dazu Tagesablauf-Band und Zahl der Abfahrten bis zur gezeigten Uhrzeit.

## Referenz-Code
- iOS: `Features/Replay/DayReplayView.swift`, `Core/Analysis/DayTimeline.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/replay/DayReplayScreen.kt`, `DayTimeline` in `core/.../core/analysis/Technique.kt`
