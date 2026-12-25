# Abfahrts-Analyse, Rekorde und Pisten-Sammlung

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.3 (Build 9), Bestzeit-Vergleich je Piste seit 0.9 (Build 28);
Sprünge auch auf der fusionierten Bahn, Sprung-Liste und Tempo im Höhenprofil: iOS ✅ seit 4.6, Android ✅ seit 4.6 (Build 43); Wo die Zeit blieb: iOS ✅ seit 4.13, Android ✅ seit 4.13 (Build 50)

## Was es tut
Zeigt je Abfahrt Heatmap und Höhenprofil, sammelt Rekorde und gefahrene Pisten.

## Verhalten
- Heatmap: Track nach Tempo eingefärbt (feste Skala 0–80 km/h, `SpeedScale`), schnellster Punkt markiert
  (über 3 Punkte gehalten), Legende.
- **Sprünge auf der Karte** (Mint mit dunklem Rand, „Sprung 0,6 s“): nur auf der Karte einer Abfahrt und nur ihre
  eigenen. Die Karte des ganzen Tages zeigt keine, sondern nur die Stelle mit der
  Höchstgeschwindigkeit des Tages (Gregs Wunsch, Build 43; gleiche Zahl wie „Spitze“). Seit 4.6 auch, wenn die Karte die fusionierte Bahn zeigt (Profile Technik und
  Maximal). Liegen viele beieinander, bleibt der Punkt und der Text fällt weg. Eine Landung in der letzten Sekunde
  (Trackpunkt direkt nach dem Ende) gehört noch zur Abfahrt.
- **Liste „Sprünge“** in der Abfahrt, immer offen: Flugzeit, geschätzte Höhe und Weite, Landung, Tempo; Antippen zeigt die Stelle auf
  Karte und Höhenprofil. Ohne Sprung „keine erkannt“, ohne Bewegungsdaten gar keine Liste.
- **Höhenprofil** nach Strecke, im Tagesdetail nach Uhrzeit. Kurz antippen oder halten und ziehen wählt eine Stelle, sie bleibt nach dem
  Loslassen stehen: Tempo, Höhe und Strecke bzw. Uhrzeit stehen darüber, auf der Karte steht das Tempo an der Markierung.
  Sprünge sind auch im Profil eingezeichnet; beim Tag zieht ein Sprung in der Nähe des Fingers (1 % der Breite) die Auswahl an.
- **Vergleich mit der Bestzeit** (seit iOS 4.1): unter den vier Werten einer Abfahrt „Deine schnellste Fahrt auf Piste 13“ oder
  „0:12 hinter deiner Bestzeit“ mit Platz und Datum. Verglichen wird die Zeit auf der Hauptpiste, nur mit Fahrten, deren
  Strecke darauf höchstens 12 % abweicht, und ab 300 m. Ohne zweite vergleichbare Fahrt steht nichts da.
- **Wo die Zeit blieb** (seit iOS 4.13, `RunDuel`): darunter eine zugeklappte Tafel mit derselben Vergleichsfahrt, Meter für Meter: Abstand in
  Sekunden oder Tempo beider Fahrten über der Strecke, das 200-m-Stück mit dem größten Verlust und Gewinn (ab 1,5 s) und die
  Stehzeit. Beide Spuren liegen auf der geglätteten Spur dieser Fahrt (± 60 m gemittelt), damit weite Schwünge die Strecke nicht
  verlängern; höchstens 70 m daneben, mindestens 300 m gemeinsam.
- Rekorde (Saison): längster Tag, Höchsttempo, meiste Höhenmeter usw., führen zum Tag; Darstellung als Lifttickets.
- Pisten-Sammlung: nummerierte Pisten je Farbe und Teilgebiet, Abzeichen.
- **Fortschritt auf der Karte** (seit iOS 4.63, Android ⏳; Berg → Pisten & Lifte): „Gefahren“ zeigt die gefahrenen Pisten mit Nummer in ihrer Farbe, „Fehlen
  noch“ die anderen; alles Übrige samt Skiwegen ist blass, Lifte bleiben. Antippen öffnet das Pistenblatt über der Karte. Zählt wie der Fortschritt, mit heute.
- **Pisten-Fortschritt (seit 3.0, Berg → Pisten)**: Ring mit Prozent, „9 von 77 Pisten“, „noch N bis X %“ zur nächsten
  Schwelle (10 / 25 / 50 / 75 / 100 %), Balken je Farbe (blau/rot/schwarz/Route, z. B. 3/17), nächste offene Piste
  in deiner Nähe (Abstand zum nächsten Punkt ihrer Linie; ohne Standort im Gebiet ab der Idalp) mit „Hinführen“
  (Navigation) und „Details“, dazu alle Pisten einer Farbe als Kacheln (gefahren = in Pistenfarbe mit Haken).
- **Abfahrten des Tages (seit 3.0)**: ein Balken je Abfahrt, Höhe = Höhenmeter, Farbe = Piste (Hauptpiste der
  Abfahrt, sonst Violett), Legende „Blau 6 · Rot 8 …“ und „18 Fahrten auf 11 Pisten“. Antippen wählt (Marker-Rand,
  Kurzinfo), zweites Antippen öffnet. Auf Heute (Tafel → Fahrten) und im Tagesdetail.
  Auf Heute bekommt jede fertige Abfahrt ihre Piste schon unterwegs (iOS seit Build 35, gerechnet nur bei offener Tafel). Die
  laufende bleibt ohne Farbe und zählt nicht als „Abseits“; das steht nur bei Abfahrten, die wirklich neben den Pisten lagen.
- **Spitze am Hang** (seit iOS 4.64, `TopSpeedSlope`, Android ⏳; Abfahrt → „Alle Zahlen“): Gefälle an der schnellsten Stelle (Geländemodell, 30 m davor bis 30 m
  danach) und das geschätzte Tempo entlang des Hangs = Spitze · √(1 + Gefälle²). Annahme: iOS meldet waagrechtes Tempo; Apple sagt es nicht. Deshalb nur ein
  Zusatzwert, „Spitze“ und Rekorde bleiben gemessen.
- **Höchsttempo einer Abfahrt**: „Spitze“, Höhenprofil und Kartenmarke nennen dieselbe Zahl (drei Messungen lang gehalten).
- **Kacheln mit Mini-Grafik (seit 3.0, auf iOS bis 3.5)**: Bergab (Balken je Abfahrt, höchste hervorgehoben), Strecke (kumulierte
  Linie), Abfahrten (Punktreihe), Zeit (geteilt Piste/Lift/Pause), Spitze (Linie, höchster Punkt markiert,
  „in Abfahrt n“), Lifte (Balken Höhenmeter je Liftfahrt).

## Referenz-Code
- iOS: `Core/Analysis/RunAnalysis.swift`, `Records.swift`, `PisteCollection.swift`, `PisteProgress.swift`, `Features/Analysis/`,
  `DesignSystem/DayCharts.swift`,
  `Features/Stats/PisteCollectionView.swift`, `Features/Mountain/MountainView.swift` (`PistesPage`)
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/`, `app/.../features/history/DayDetailScreen.kt` (RunDetailScreen)
