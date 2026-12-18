# Sturz-Hinweis

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Fragt nach einem möglichen Sturz „Alles in Ordnung?“ und bietet Notrufnummern und Standort-Teilen an.

## Verhalten
- Auslöser: ≥ 30 km/h → < 1 m/s innerhalb 3 s, danach 45 s innerhalb 15 m, nicht an einer Talstation (120 m).
  Mit Bewegungssensoren zusätzlich Stoß ≥ 1,5 g nötig.
- Blatt mit 112 / 140 (Bergrettung AT) / 1414 (Rega CH), Standort teilen; im Hintergrund als Mitteilung.
- Schalter „Sturz-Hinweis“ (Standard an).

## Referenz-Code
- iOS: `Core/Safety/FallDetector.swift`, `Features/Safety/FallAlertView.swift`, `Services/FallNotifier.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/safety/`, `app/.../features/safety/FallAlert.kt`, `app/.../services/Notifications.kt`

## Plattform-Unterschiede
Android: Hinweis als Mitteilung mit hoher Priorität und als Dialog in der App. „Standort teilen“ schickt einen
OpenStreetMap-Link statt eines Apple-Karten-Links.

## Tests
Kein Fehlalarm in den Replays; UI-Test mit `-simulateFall`.
