# Pisten- und Lift-Detail

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Blatt mit Fakten zur Piste bzw. zum Lift und deiner eigenen Statistik darauf.

## Verhalten
- Öffnet sich beim Antippen auf der Karte oder aus Listen („deine Pisten/Lifte“).
- Kopf mit „Schon gefahren“ / „Noch nicht gefahren“.
- Pisten mit hinterlegtem Video: Karte „Video der Piste“ ([Pisten-Videos](piste-videos.md)).
- Pisten: Sonnenzeiten von heute im Kopf und Abschnitt „Sonne heute“ (`sun.md`).
- „Die Piste“ / „Der Lift“: Länge, Start/Ziel-Höhe, Gefälle, geschätzte Fahrzeit (25 km/h); Lifte: Fahrzeit laut
  Plan, Tempo, Kapazität.
- „Deine Zeiten“: Anzahl, Tage, Bestzeit, Ø-Zeit, Höchsttempo, bestes Ø-Tempo, Strecke; Lifte: Ø/längste Wartezeit,
  Ø Fahrzeit, Höhenmeter. Bestzeit/Ø nur aus Fahrten ab der halben üblichen Strecke.
- „Deine Fahrten“: Liste, führt zum Tag.

## Referenz-Code
- iOS: `Features/Map/ElementDetailSheet.swift`, `ElementStatsViews.swift`, `Core/Analysis/ElementStats.swift`,
  `Core/Domain/ElementFacts.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/element/ElementDetailScreen.kt`
