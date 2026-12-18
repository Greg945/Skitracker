# Skitage, Tagesdetail und Saison

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeigt alle Skitage und je Tag Kennzahlen, Abfahrten, Liftfahrten, Pisten und Lifte.

## Verhalten
- Tab **Saison**: Saison-Gebirge aus den Tagesreliefs, Umschalter Skitage | Rekorde.
- Tagesdetail: Kopf mit Tagesrelief, Kennzahlen als Gruppen, Umschalter Abfahrten/Liftfahrten/Pisten/Lifte,
  Karte, Höhenverlauf, Teilen, Tag abspielen.
- Während der Aufnahme auf Heute: „Bisherige Fahrten“ (Auswertung auf Abruf, nichts gespeichert).
- Tage löschen: Wischen, Kontextmenü, Bearbeiten; immer mit Rückfrage.
- Tab **Berg**: Landschaft mit Wetter, Pistenplan, Pisten-Sammlung, Wartezeiten, deine Pisten/Lifte.

## Referenz-Code
- iOS: `Features/Season/`, `Features/History/`, `Features/Mountain/`, `Features/Today/LiveDayView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/store/`, `app/.../features/history/DayDetailScreen.kt`, `app/.../features/season/SeasonScreen.kt`
