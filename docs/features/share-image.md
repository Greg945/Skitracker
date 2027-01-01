# Teilen-Bild

**Stand:** iOS ✅ seit 1.0 · Android ✅, neuer Stil (Kobalt) seit 4.14 (Build 51)

## Was es tut
Erzeugt ein Bild des Skitags (Track nach Tempo eingefärbt, Kennzahlen) zum Teilen.

## Verhalten
- Knopf „Teilen“ im Tagesdetail; Bild 360×450 pt in dreifacher Auflösung, Track ohne Karte auf weißer Tafel, seit iOS 4.14 und Android 4.14 auf Kobalt.
- Darunter „Zu Strava“ (`strava-export.md`, Android seit 5.06). GPX gibt es nur unter Skitag → Daten (`recording-log.md`).

## Referenz-Code
- iOS: `Features/Share/ShareDayView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/share/ShareCard.kt`, `ShareDayScreen.kt`

## Plattform-Unterschiede
Android: Bild (1080 × 1350) wird mit `Canvas` gezeichnet und über das Android-Teilen-Menü verschickt.
