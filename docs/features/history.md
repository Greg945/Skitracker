# Skitage, Tagesdetail und Verlauf

**Stand:** iOS ✅ seit 1.0, neu gegliedert seit 3.0 und 4.0, Urlaube seit 4.10 (Android ✅ seit 4.10, Build 47) · Android ✅ seit 0.4 (Build 14), Aufbau wie iOS 4.0 seit 1.1 (Build 30)

## Was es tut
Zeigt alle Skitage und je Tag Kennzahlen, Abfahrten, Liftfahrten, Pisten und Lifte.

## Verhalten (iOS ab 4.0)
- **Winter** zählen vom 1. Juli bis 30. Juni („Winter 2026/27“). Verlauf und Profil zeigen den neuesten Winter; mit mehr
  als einem gibt es eine Auswahl (dazu „Alle Winter“). Pisten-Fortschritt und Abzeichen zählen immer über alle Winter.
- Tab **Verlauf** mit zwei Unter-Tabs:
  - **Tage**: Saison-Gebirge, Höhenmeter groß, Kacheln, Liste mit Datum-Sticker und Relief. Liegen die Tage in mehreren Monaten, hat jeder
    Monat seinen Abschnitt mit Zahl der Skitage und Höhenmetern (seit 4.84; Testtage zählen nicht zu den Höhenmetern).
  - **Bestwerte**: der wichtigste Rekord als Liftticket, die anderen als Kacheln zu zweit (seit 4.83, vorher alle als Lifttickets), Trend (Höhenmeter, Tempo, Technik), Sprünge, Abzeichen. Was leer wäre,
    fehlt ganz.
- **Urlaube** (seit iOS 4.10): Skitage mit höchstens zwei Ruhetagen dazwischen stehen über der Tagesliste als ein Urlaub (ab zwei
  Kalendertagen, `SkiTrip.maxDayDistance` = 3; Testtage beim Gehen zählen nicht, nichts wird gespeichert). Antippen zeigt Summen, die
  Tage im Vergleich (Bergab, Abfahrten, Spitze, Fahrzeit), verschiedene und zum ersten Mal gefahrene Pisten, die Zeitaufteilung
  und die Bestwerte. Teilen als Bild.
- **Tagesdetail**: Karte bildschirmfüllend, darüber ein ziehbares Blatt (30 % / 58 % / 90 %) mit zwei Unter-Tabs:
  - **Tag**: Höhenmeter groß, Kacheln, wie die Zeit verging, Höhenverlauf.
  - **Fahrten**: Balken je Abfahrt in Pistenfarbe, darunter Abfahrten, Lifte oder Pisten als Karten.
  - Balken antippen hebt die Abfahrt auf der Karte hervor. Die Höhenmeter des Tages sind die Summe seiner Abfahrten,
    überall gleich gerechnet (live, im Verlauf, nach Korrekturen; auf iOS lückenlos seit 4.75, davor zählte an normalen Tagen auch das
    Schieben zum Lift mit, rund 2 %).
- **Laden im Hintergrund** (seit 4.83): Skitage, Abfahrten, Bestwerte und Summen werden neben der Oberfläche gelesen; die Seite öffnet sofort und
  füllt sich gleich danach. Der zuletzt geöffnete Tag bleibt im Speicher. Android seit 4.94 (Build 143.14): auch Summen, Technik und Reliefs, bis sich ein Skitag ändert.
- **Abfahrt/Liftfahrt**: Karte, vier Werte, Höhenprofil. Technik, Schwünge, Sprünge, Bahn und alle Zahlen sind
  zugeklappte Tafeln mit dem Ergebnis im Titel. „Wo die Zeit blieb“ erscheint nur, wenn sich die beiden Fahrten irgendwo um mindestens 1 s
  unterscheiden (seit 4.83).
- **Beenden** (seit 4.89, Build 138): Die Sensoren sind sofort aus und alles ist gesichert, die Auswertung läuft im Hintergrund; so lange steht auf dem Knopf
  „Wird ausgewertet …“. Endet die App dabei, ist der Tag auf iOS noch offen und läuft beim nächsten Öffnen weiter; auf Android ist er schon abgeschlossen. Siri, Auto-Stopp und Replays werten wie bisher sofort aus.
- **Rückblick** nach „Skitag beenden“: Höhenmeter, Relief, drei Werte, neue Bestwerte und neue Pisten, Teilen. Gibt es
  einen Vorschlag zum Abschneiden der Heimfahrt, steht er hier (`day-edit.md`).
- **Einordnung** im Tagesdetail (seit iOS 4.36 und Android 4.36, `DayStanding`): Rang nach Höhenmetern unter den Skitagen desselben Winters und
  Abweichung vom Schnitt der anderen Tage, unter 5 % „wie dein Schnitt“. Ab drei Tagen; Tage ohne Abfahrt und Testtage zählen nicht.
- Während der Aufnahme auf Heute: „Bisherige Fahrten“ (Auswertung auf Abruf, nichts gespeichert), seit iOS 4.14 mit denselben Karten wie das Tagesdetail.
- Tage löschen: Wischen, Kontextmenü, Bearbeiten; immer mit Rückfrage.
- Tab **Berg** mit drei Unter-Tabs: **Übersicht** (offene Lifte und Pisten, Heimweg, Wetter, Lawinenstufe, Freund am
  Berg, Webcams, Restaurants, Pistenplan; auf beiden gleich seit 5.10), **Pisten & Lifte** (Fortschritt, nächste neue Piste, Wartezeiten), **Navi**, seit 5.11 **Bus** (`bus.md`).
- Tab **Profil**: **Ich** (Name, Farbe, Werte des Winters) und **Freunde**.
- Einstellungen nur noch über das Zahnrad.

### Bis iOS 3.5 (Android bis 1.0)
Verlauf mit Tage · Rekorde · Trends · Sprünge, Tagesdetail mit Übersicht · Abfahrten · Schwünge · Sprünge · Gebiet, Berg mit
Übersicht · Pisten · Navi · Lifte · Plan, Profil mit Ich · Freunde · Abzeichen · Einstellungen.

## Referenz-Code
- iOS: `Features/HistoryTab/` (`HistoryView`, `SeasonTotals`), `Features/History/` (`DayDetailView`, `TechniqueTotals`),
  `Features/Mountain/`, `Features/Profile/`, `Features/Today/LiveDayView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/store/`, `app/.../features/history/HistoryScreen.kt`, `DayDetailSheet.kt`, `DayDetailScreen.kt` (Fahrt-Detail), `app/.../features/mountain/MountainScreen.kt`, `app/.../features/profile/ProfileScreen.kt`

## Plattform-Unterschiede
- Android: Die Unter-Teile (Pisten/Lifte, Rekorde/Trends/Sprünge/Abzeichen, Abfahrten/Schwünge/Sprünge/Pisten) wählt eine
  kleine Auswahl oben auf der Seite. Der Rückblick ist eine eigene Seite, die nach „Beenden und speichern“ aufgeht.
  Karte und Pistenplan wechselt auf Heute ein runder Knopf rechts oben.
- Android: Das Blatt rastet bei 30 %, 58 % und 90 % ein (Ziehen mit Vibration), Datum und Zeiten in de-AT. Notiz und
  Löschen liegen im Menü oben rechts. Tage löschen im Verlauf mit langem Druck und Rückfrage.
