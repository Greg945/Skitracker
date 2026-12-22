# Entwickler-Werkzeuge (Sensoren live, Sensor-Labor, Replay-Diagnose)

**Stand:** iOS ✅ seit 1.0 · Android 🟡

## Was es tut
Hilft beim Prüfen ohne echten Skitag.

## Verhalten
- Einstellungen → Entwickler → **Sensoren live**: Rohwerte aller Sensoren mit Rate, Alter, Zählern.
- **Sensor-Labor** (wie phyphox): 10 Sensoren mit Live-Kurven, CSV-Export, Experimente Hangneigung und Höhen-Vergleich.
- **Replay-Diagnose / Testmodus**: `.skireplay` in die echte Pipeline einspeisen, Tempo bis 300× oder sofort.
- Versionsanzeige mit Änderungen unten in den Einstellungen.

## Referenz-Code
- iOS: `Features/Debug/`, `Features/SensorLab/`, `Infrastructure/Replay/`, `Core/Sensors/SensorSnapshot.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/debug/SensorDebugScreen.kt`, Testmodus in `app/.../features/settings/SettingsScreen.kt`, `core/.../core/replay/`

## Plattform-Unterschiede
Android: „Sensoren live“ und der Testmodus (Gehen, Replay als Datenquelle, Rohdaten mitschreiben) sind portiert.
Sensor-Labor (Einzelsensoren mit Kurven, CSV), die eigene Replay-Diagnose, der Fusions-A/B-Vergleich und die
Höhenquelle im Sensor-Inspektor fehlen noch; ein Replay lässt sich über
den Testmodus abspielen. Aktivitäts-Werte gibt es auf Android nicht. Rohdaten liegen im App-Speicher unter `Replays/`.
