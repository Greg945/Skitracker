# Sprachbefehle und Kurzbefehle

**Stand:** iOS ✅ seit 1.0 · Android ✅ (Shortcuts) seit 0.2

## Was es tut
Skitag starten, beenden und Stand abfragen ohne die App zu öffnen.

## Verhalten
- Skitag starten, Skitag beenden, Stand (Abfahrten, Höhenmeter, Höchsttempo) und Notfall (`emergency.md`).
- Letzte Abfahrt (seit iOS 4.38, Android 4.38 als Kurzbefehl, der den Text zeigt und vorliest): derselbe Text wie die Ansage im Lift (`run-voice.md`). Wer gerade fährt, hört die Abfahrt davor.
- Deutsche Phrasen.

## Referenz-Code
- iOS: `App/Intents/SkiDayIntents.swift` (App Intents, Siri)
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/src/main/res/xml/shortcuts.xml`, `app/.../app/MainActivity.kt`

## Plattform-Unterschiede
Android: App Shortcuts (`shortcuts.xml`, lange auf das Symbol drücken): „Skitag starten“, „Skitag beenden“,
„Wie läuft's?“, „Notfall“, „Letzte Abfahrt“. Kein Siri; Google-Assistant-Anbindung und Schnellstart-Kachel gibt es (noch) nicht.
