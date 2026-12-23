# Abfahrts-Analyse, Rekorde und Pisten-Sammlung

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.3 (Build 9), Bestzeit-Vergleich je Piste seit 0.9 (Build 28)

## Was es tut
Zeigt je Abfahrt Heatmap und Höhenprofil, sammelt Rekorde und gefahrene Pisten.

## Verhalten
- Heatmap: Track nach Tempo eingefärbt (feste Skala 0–80 km/h, `SpeedScale`), schnellster Punkt markiert
  (über 3 Punkte gehalten), Legende, Sprünge als violette Punkte.
- Höhenprofil nach Strecke; Tippen markiert die Stelle auf der Karte. Tagesdetail: Höhenverlauf des Tages.
- **Vergleich mit der Bestzeit** (seit iOS 4.1): unter den vier Werten einer Abfahrt „Deine schnellste Fahrt auf Piste 13“ oder
  „0:12 hinter deiner Bestzeit“ mit Platz und Datum. Verglichen wird die Zeit auf der Hauptpiste, nur mit Fahrten, deren
  Strecke darauf höchstens 12 % abweicht, und ab 300 m. Ohne zweite vergleichbare Fahrt steht nichts da.
- Rekorde (Saison): längster Tag, Höchsttempo, meiste Höhenmeter usw., führen zum Tag; Darstellung als Lifttickets.
- Pisten-Sammlung: nummerierte Pisten je Farbe und Teilgebiet, Abzeichen.
- **Pisten-Fortschritt (seit 3.0, Berg → Pisten)**: Ring mit Prozent, „9 von 77 Pisten“, „noch N bis X %“ zur nächsten
  Schwelle (10 / 25 / 50 / 75 / 100 %), Balken je Farbe (blau/rot/schwarz/Route, z. B. 3/17), nächste offene Piste
  in deiner Nähe (Abstand zum nächsten Punkt ihrer Linie; ohne Standort im Gebiet ab der Idalp) mit „Hinführen“
  (Navigation) und „Details“, dazu alle Pisten einer Farbe als Kacheln (gefahren = in Pistenfarbe mit Haken).
- **Abfahrten des Tages (seit 3.0)**: ein Balken je Abfahrt, Höhe = Höhenmeter, Farbe = Piste (Hauptpiste der
  Abfahrt, sonst Violett), Legende „Blau 6 · Rot 8 …“ und „18 Fahrten auf 11 Pisten“. Antippen wählt (Marker-Rand,
  Kurzinfo), zweites Antippen öffnet. Auf Heute (Tafel → Fahrten) und im Tagesdetail.
  Auf Heute bekommt jede fertige Abfahrt ihre Piste schon unterwegs (iOS seit Build 35, gerechnet nur bei offener Tafel). Die
  laufende bleibt ohne Farbe und zählt nicht als „Abseits“; das steht nur bei Abfahrten, die wirklich neben den Pisten lagen.
- **Höchsttempo einer Abfahrt**: „Spitze“, Höhenprofil und Kartenmarke nennen dieselbe Zahl (drei Messungen lang gehalten).
- **Kacheln mit Mini-Grafik (seit 3.0, auf iOS bis 3.5)**: Bergab (Balken je Abfahrt, höchste hervorgehoben), Strecke (kumulierte
  Linie), Abfahrten (Punktreihe), Zeit (geteilt Piste/Lift/Pause), Spitze (Linie, höchster Punkt markiert,
  „in Abfahrt n“), Lifte (Balken Höhenmeter je Liftfahrt).

## Referenz-Code
- iOS: `Core/Analysis/RunAnalysis.swift`, `Records.swift`, `PisteCollection.swift`, `PisteProgress.swift`, `Features/Analysis/`,
  `DesignSystem/DayCharts.swift`,
  `Features/Stats/PisteCollectionView.swift`, `Features/Mountain/MountainView.swift` (`PistesPage`)
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/`, `app/.../features/history/DayDetailScreen.kt` (RunDetailScreen)
