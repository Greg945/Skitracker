# Design „Plakat 1936“ (nur im Branch `design/plakat-1936`)

**Stand:** iOS ✅ in diesem Branch (4.86) · Android nicht geplant · auf `main` nur Farben und App-Symbol

## Was es tut
Die ganze App sieht aus wie ein Skiplakat der 1930er: flache Farbflächen, ein großes Bild je Seite, große Zahlen, eine geometrische Schrift.
Gregs Wahl vom 26.12.2026 aus 30 Entwürfen (Nummer 7).

## Regeln
- Farben: Nachtblau `#14284F`, Rot `#D42A34`, Eis `#A9CBE0`, Gletscherblau `#5F8FB8`, Tannengrün `#1C5247`, Papier `#FBFDFF`. Pistenfarben bleiben echt.
- Keine Verläufe, Ränder, Schatten oder runden Ecken (Ausnahmen: Schalter, Regler und Bestwert-Abzeichen).
- Gewählt ist Nachtblau, der Hauptknopf rot. Was man antippen kann, trägt unten einen nachtblauen Balken.
- Schrift: Jost (SIL Open Font License 1.1, `Shared/Jost-OFL.txt`), skaliert mit der Schriftgröße des iPhones. Steht nie auf dem Berg.

## Verhalten
- **Heute** hat drei Ansichten: Plakat (Standard), Karte, Pistenplan.
  - Vor dem Start: Gondel vor dem Gipfel, Ort und Datum. Wird der Platz knapp, schrumpft die Schrift und verschwindet zuletzt.
  - Auf der Piste: Blick über die Skispitzen, riesig das Tempo, daneben Piste und Höhe.
  - Im Lift: Die Gondel steht dort, wo man gerade ist, statt des Tempos die Minuten bis zur Station.
  - Pause: Hütte im Schnee.
  - Unten „Skitag beenden“ mit den Höhenmetern, „Mehr“ öffnet die ganze Tafel. Dringende Hinweise stehen auch auf dem Plakat.
- **Verlauf, Tage**: Plakatwand („Neun Plakate“), drei nebeneinander, je Skitag eines mit Datum und Höhenmetern.
  - Der Gipfel ist so hoch wie die Höhenmeter des Tages, gemessen am besten Tag.
  - Motive: meiste Höhenmeter = Sonne, schnellster der übrigen Tage = Ski, danach meiste Abfahrten = Gondel, erster übriger Tag = roter Hang, sonst
    abwechselnd Tannen, Hütte, Mond, Gondel.
  - Löschen über den Stift oder durch langes Drücken (kein Wischen mehr), immer mit Rückfrage.
- **Rückblick und Teilen-Bild** sind ein großes Plakat des Tages.
- **Leiste unten**: vier Wörter, das gewählte weiß auf Nachtblau. Mit offener Tastatur und im Vollbild ist sie weg.
- Glas-Leisten von iOS 26 sind aus (`UIDesignRequiresCompatibility`).

## Referenz-Code
- `DesignSystem/Theme.swift`, `DesignSystem/PosterArt.swift`, `Shared/PosterFont.swift`
- `Features/Today/TodayPoster.swift`, `App/PosterTabBar.swift`, `PosterLooks` und `PosterCell` in `Features/HistoryTab/HistoryView.swift`

## Offen
- UI-Tests sind nicht angepasst: Wischen zum Löschen gibt es nicht mehr, „Heute“ beginnt mit dem Plakat statt mit der Karte.
- Der Sperrbildschirm hat die neuen Farben, ist aber noch nicht angesehen. Überschriften in Listen stehen in Großbuchstaben.
