# Abfahrts-Analyse, Rekorde und Pisten-Sammlung

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeigt je Abfahrt Heatmap und Höhenprofil, sammelt Rekorde und gefahrene Pisten.

## Verhalten
- Heatmap: Track nach Tempo eingefärbt (feste Skala 0–80 km/h, `SpeedScale`), schnellster Punkt markiert
  (über 3 Punkte gehalten), Legende, Sprünge als violette Punkte.
- Höhenprofil nach Strecke; Tippen markiert die Stelle auf der Karte. Tagesdetail: Höhenverlauf des Tages.
- Rekorde (Saison): längster Tag, Höchsttempo, meiste Höhenmeter usw., führen zum Tag; Darstellung als Lifttickets.
- Pisten-Sammlung: nummerierte Pisten je Farbe und Teilgebiet, Abzeichen.

## Referenz-Code
- iOS: `Core/Analysis/RunAnalysis.swift`, `Records.swift`, `PisteCollection.swift`, `Features/Analysis/`,
  `Features/Stats/PisteCollectionView.swift`, `Features/Season/`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/`, `app/.../features/history/DayDetailScreen.kt` (RunDetailScreen)
