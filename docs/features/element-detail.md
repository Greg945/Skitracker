# Pisten- und Lift-Detail

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2

## Was es tut
Blatt mit Fakten zur Piste bzw. zum Lift und deiner eigenen Statistik darauf.

## Verhalten
- Öffnet sich beim Antippen auf der Karte oder aus Listen („deine Pisten/Lifte“).
- **Kopf:** Nummer, Name, Sterne, Sonnenzeit und „5× gefahren an 5 Tagen“ bzw. „Noch nicht gefahren“.
- **Drei Seiten** (seit 4.83, vorher eine lange Liste): „Die Piste“ / „Der Lift“ (Fakten, Höhenprofil, Lifte, Sonne, Video ganz unten), „Bewertungen“
  (nur Pisten) und „Deine Fahrten“ (nur wenn gefahren). Gibt es nur eine Seite, fehlt die Auswahl. Noch nie gefahrene Pisten zeigen keine eigene
  Tafel „Zahlen“, weil Länge, Höhenmeter und Fahrzeit schon im Kopf stehen.
- Knöpfe ganz oben (seit 4.89, vorher unter dem Kopf): **Hierhin navigieren** (früher „Hinführen“) startet die Navi zum Start der Piste bzw. zur Talstation. Seit
  4.89 ist der Knopf immer da: Er holt den Standort selbst (höchstens 5 s). Ist man nicht im Skigebiet oder fehlt der Standort, öffnet er die Route in
  Berg → Navi ab dem gewählten Start. Vorher erschien er nur, wenn der Standort schon bekannt war, auf „Heute“ also nur während einer Aufnahme.
  Gemieden wird, was zu ist oder nicht zum Können passt. **Auf der Karte** wechselt zu Heute und hebt die Piste dort hervor (nicht, wenn das Blatt schon
  über der Karte liegt).
- Pisten mit hinterlegtem Video: Karte „Video der Piste“ ([Pisten-Videos](piste-videos.md)).
- **Höhenprofil** jeder Piste (seit 4.53, `PisteProfile`), auch ohne je dort gefahren zu sein: Höhe über der Strecke von oben nach
  unten, Linie nach Steilheit gefärbt (blau bis 25 %, rot bis 40 %, darüber schwarz) mit Anteilen, steilstes Stück auf 100 m und längstes Flachstück
  (unter 6 %, ab 120 m; das Auslaufen am Ende zählt nicht). Antippen oder Ziehen zeigt Gefälle, Höhe und Strecke an der Stelle.
  Quelle: Pistenlinien aus dem Paket, Höhen alle 20 m aus dem Geländemodell, über 80 m geglättet. Besteht eine Nummer aus mehreren Wegen,
  werden sie zur längsten durchgehenden Abfahrt verbunden (Übergänge bis 60 m); übrige Stränge ab 250 m sind einzeln wählbar, höchstens 4.
  Kein Profil haben nur Verbindungsstummel unter 80 m; dort fehlt der Abschnitt.
- **Lifte und Pisten verbunden** (seit 4.60, `LiftExits`): Beim Lift stehen die „Pisten ab der Bergstation“ (geschlossene durchgestrichen),
  bei der Piste höchstens vier „Lifte zu dieser Piste“ (ohne Förderbänder). Regeln in [Abfahrten und Lifte](segments.md). Führt kein Lift direkt hin, fehlt der Abschnitt.
- **Pisten vergleichen** (seit 4.56, `PisteRanking`; Berg → Pisten & Lifte): alle Pisten mit Nummer nach steilstem Stück, Länge,
  Höhenunterschied oder nur die ohne Flachstück, dazu nach Farbe gefiltert. Jede Zeile mit kleinem Profil, geschlossene mit „zu“; Antippen
  öffnet das Pistenblatt.
- Pisten: Bewertungen von dir und deinen Freunden und „Zustand heute“ (seit iOS 4.82, `piste-ratings.md`).
- Pisten: Sonnenzeiten von heute im Kopf und Abschnitt „Sonne heute“ (`sun.md`).
- **Länge einer Piste** (seit 4.92) = längste durchgehende Abfahrt, dieselbe wie im Höhenprofil. Höhenunterschied, Gefälle und geschätzte Fahrzeit
  gehören zur selben Abfahrt. Vorher zählten alle Varianten und Abzweige zusammen: Piste 13 zeigte 2,9 statt 1,2 km. Ohne Profil zählt der längste
  einzelne Weg. Lifte: weiter alle Sektionen zusammen.
- **Zurück zur Liste** „Pisten & Lifte“: Stelle und gewählte Farbe bleiben (Android seit 4.92; iOS schon immer, dort liegt das Blatt über der Liste).
- „Die Piste“ / „Der Lift“: Länge, Start/Ziel-Höhe, Gefälle, geschätzte Fahrzeit (25 km/h); Lifte: Fahrzeit laut
  Plan, Tempo, Kapazität.
- „Deine Fahrten“, oben (seit 4.84 nur, was nicht schon im Kopf oder in der Liste steht): Ø-Zeit, bestes Ø-Tempo, Strecke insgesamt, erste Fahrt; Lifte:
  längste Wartezeit, erste Fahrt. Im Kopf: Bestzeit, Höchsttempo, Länge bzw. Ø-Wartezeit, Ø-Fahrzeit, Höhenmeter.
  Bestzeit (samt Krone), Ø-Zeit und bestes Ø-Tempo einer Piste nur aus Fahrten, die mindestens 80 % ihrer längsten durchgehenden Abfahrt abdecken
  (seit 4.91, Gregs Entscheidung vom 26.12.2026). Verbundene Wege zählen dabei zusammen, Varianten nicht (`PisteProfile.fullLength`, wie beim Höhenprofil).
  Gibt es keine solche Fahrt, steht „–“ und unter „Deine Fahrten“ der Grund. Gerechnet wird bei jeder Anzeige, gespeichert ist davon nichts. Vorher
  reichte die halbe übliche Strecke: Piste 63 (2,7 km) zeigte 0:11 min aus 122 m. Fahrten, Strecke und Höchsttempo zählen weiter alle.
- Pisten ohne eigenen Namen heißen im Kopf nach ihrer Schwierigkeit („Mittel (rot)“), die Nummer steht im Kreis daneben (seit 4.84).
- „Deine Fahrten“: Liste, führt zum Tag. Seit 5.08 darüber „Zeit gegen Freunde“ (`friend-times.md`).

## Referenz-Code
- iOS: `Features/Map/ElementDetailSheet.swift`, `ElementStatsViews.swift`, `Core/Analysis/ElementStats.swift`,
  `Core/Domain/ElementFacts.swift`, `Core/Analysis/PisteProfile.swift`, `Features/Map/PisteProfileSection.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/element/ElementDetailScreen.kt`
