# Wartezeiten

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeigt eigene Wartezeiten je Lift und Uhrzeit.

## Verhalten
- Aus eigenen Daten: Anstehen (`queue`) vor einer Liftfahrt, sonst 0; je Lift und Stunde gemittelt.
- Unter Berg → Wartezeiten. Keine öffentlichen Live-Daten.

## Referenz-Code
- iOS: `Core/Analysis/WaitTimes.swift`, `Features/Stats/WaitTimesView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/`, `app/.../features/mountain/MountainScreen.kt` (WaitTimesScreen)
