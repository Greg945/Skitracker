# Skitage, Tagesdetail und Verlauf

**Stand:** iOS ✅ seit 1.0, neu gegliedert seit 3.0 · Android 🟡 seit 0.4 (Build 11): Verlauf, Berg und Profil neu; Tagesdetail noch in der alten Form

## Was es tut
Zeigt alle Skitage und je Tag Kennzahlen, Abfahrten, Liftfahrten, Pisten und Lifte.

## Verhalten
- Tab **Verlauf** (bis 2.x „Saison“) mit Unter-Tabs:
  - **Tage**: Saison-Gebirge aus den Tagesreliefs, Höhenmeter groß, Kacheln, Liste mit Datum-Sticker und Relief.
  - **Rekorde**: Technik-Bestwerte als Sticker („Härtester Schwung x G“, „Tiefste Kurvenlage x°“, „Längster Sprung“,
    „Höchster Sprung“, je mit Abfahrt und Datum, führt zum Tag), darunter die Rekorde als Lifttickets.
  - **Trends**: Wert je Skitag (Höhenmeter, Tempo, Ø stärkste Kurvenlage, härtester Schwung) als Linie mit
    gestrichelter Trendgerade (kleinste Quadrate), Chip „+16 %“ (Trend Anfang → Ende), Punkt antippen/ziehen zeigt
    den Wert. G-Kraft-Skala „die meisten 0,3–0,6 G, du …“.
  - **Sprünge**: Kacheln (Anzahl, Airtime gesamt, längster, höchster) und Punkte je Tag (ein Punkt = n Sprünge,
    n so, dass höchstens 8 Punkte übereinander stehen), bester Tag mit Kringel.
- Tagesdetail (seit 3.0 wie bei Nieve): Karte bildschirmfüllend mit dem Track, darüber ein ziehbares Blatt
  (30 % / 58 % / 90 % der Höhe) mit Unter-Tabs **Übersicht** (Höhenmeter groß, Relief, Kacheln mit Mini-Grafik,
  Balken je Abfahrt in Pistenfarbe, Tagesablauf, Höhenverlauf) · **Abfahrten** (Abfahrten/Lifte/Pisten als Karten)
  · **Schwünge** (je Abfahrt Anzahl, tiefste Lage, G-Kraft; ohne Sensoren GPS-Schätzung) · **Sprünge** (bester
  Sprung mit Airtime/Höhe/Landung, Punkte je Abfahrt, Liste) · **Gebiet** (Pisten als Chips, Lifte). Eine gewählte
  Abfahrt (Balken antippen) wird auf der Karte als Heatmap hervorgehoben und schwebt oben als Karte mit
  Höhenprofil und vier Werten; Wischen/Pfeile wechseln die Abfahrt, „Analyse öffnen“ führt zum Abfahrtsdetail.
  Abspielen und große Karte als runde Knöpfe im Blattkopf, Teilen/Löschen oben.
- Während der Aufnahme auf Heute: „Bisherige Fahrten“ (Auswertung auf Abruf, nichts gespeichert).
- Tage löschen: Wischen, Kontextmenü, Bearbeiten; immer mit Rückfrage.
- Tab **Berg** mit Unter-Tabs: Übersicht (Landschaft mit Wetter, Fortschritt, Wartezeit, Freund am Berg,
  Pistenplan, Wetter), Pisten (siehe `run-analysis.md`), Navi (siehe `navigation.md`), Lifte (Wartezeiten, deine Lifte
  mit Balken), Plan (Pistenplan mit Standort und Freunden).
- Tab **Profil** (neu): Ich, Crew (siehe `crew.md`), Abzeichen (Medaillen in Bronze/Silber/Gold nach Fortschritt
  auf dunklem Grund: Pisten-Abzeichen, Tempoteufel 100 km/h, Flugzeit 1,0 s, Carving-Maschine 300 Schwünge),
  Einstellungen.

## Referenz-Code
- iOS: `Features/HistoryTab/` (`HistoryView`, `SeasonTotals`), `Features/History/` (`DayDetailView`, `TechniqueTotals`),
  `Features/Mountain/`, `Features/Profile/`, `Features/Today/LiveDayView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/store/`, `app/.../features/history/HistoryScreen.kt`, `DayDetailScreen.kt`, `app/.../features/mountain/MountainScreen.kt`, `app/.../features/profile/ProfileScreen.kt`

## Plattform-Unterschiede
- Android: Das Tagesdetail ist noch die Liste aus 2.x (mit Fusion und Schwüngen), ohne Karte mit ziehbarem Blatt
  und Unter-Tabs. Tage löschen mit langem Druck und Rückfrage.
