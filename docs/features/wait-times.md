# Wartezeiten

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeigt eigene Wartezeiten je Lift und Uhrzeit.

## Verhalten
- Aus eigenen Daten: Anstehen (`queue`) vor einer Liftfahrt, sonst 0; je Lift und Stunde gemittelt.
- **Schlange in Schritten** (seit iOS 4.78, `SegmentDetector` Version 4, Android ⏳): Stehen und Aufrücken bis 120 m vor dem Einstieg zählt als ein einziges Anstehen,
  wenn man je höchstens 4 min steht und je höchstens 60 m aufrückt, zusammen bis 20 min. Vorher zählte nur das letzte Stehen (von 6 min blieb
  1 min oder nichts). Eine längere Pause in der Hütte daneben zählt nicht.
- „Am ruhigsten“ nennt seit iOS 4.78 nur Stunden mit mindestens drei Liftfahrten.
- Unter Berg → Wartezeiten. Keine öffentlichen Live-Daten.

## Referenz-Code
- iOS: `Core/Analysis/WaitTimes.swift`, `Features/Stats/WaitTimesView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/`, `app/.../features/mountain/MountainScreen.kt` (WaitTimesScreen)
