# Pisten- und Lift-Detail

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2

## Was es tut
Blatt mit Fakten zur Piste bzw. zum Lift und deiner eigenen Statistik darauf.

## Verhalten
- Öffnet sich beim Antippen auf der Karte oder aus Listen („deine Pisten/Lifte“).
- **Kopf:** Nummer, Name, Sterne, Sonnenzeit und „5× gefahren an 5 Tagen“ bzw. „Noch nicht gefahren“.
- **Drei Seiten** (seit iOS 4.83, vorher eine lange Liste): „Die Piste“ / „Der Lift“ (Fakten, Höhenprofil, Lifte, Sonne, Video ganz unten), „Bewertungen“
  (nur Pisten) und „Deine Fahrten“ (nur wenn gefahren). Gibt es nur eine Seite, fehlt die Auswahl. Noch nie gefahrene Pisten zeigen keine eigene
  Tafel „Zahlen“, weil Länge, Höhenmeter und Fahrzeit schon im Kopf stehen.
- Knöpfe unter dem Kopf (seit 4.59): **Hinführen** startet die Navi zum Start der Piste bzw. zur Talstation (nur mit Standort im
  Skigebiet; gemieden wird, was zu ist oder nicht zum Können passt), **Auf der Karte** wechselt zu Heute und hebt die Piste dort hervor (nicht, wenn das Blatt schon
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
- Pisten: Bewertungen von dir und der Crew und „Zustand heute“ (seit iOS 4.82, `piste-ratings.md`).
- Pisten: Sonnenzeiten von heute im Kopf und Abschnitt „Sonne heute“ (`sun.md`).
- „Die Piste“ / „Der Lift“: Länge, Start/Ziel-Höhe, Gefälle, geschätzte Fahrzeit (25 km/h); Lifte: Fahrzeit laut
  Plan, Tempo, Kapazität.
- „Deine Fahrten“, oben (seit iOS 4.84 nur, was nicht schon im Kopf oder in der Liste steht): Ø-Zeit, bestes Ø-Tempo, Strecke insgesamt, erste Fahrt; Lifte:
  längste Wartezeit, erste Fahrt. Im Kopf: Bestzeit, Höchsttempo, Länge bzw. Ø-Wartezeit, Ø-Fahrzeit, Höhenmeter. Bestzeit/Ø nur aus Fahrten ab
  der halben üblichen Strecke. Android zeigt weiter alle Werte in einer Tafel.
- Pisten ohne eigenen Namen heißen im Kopf nach ihrer Schwierigkeit („Mittel (rot)“), die Nummer steht im Kreis daneben (seit iOS 4.84).
- „Deine Fahrten“: Liste, führt zum Tag.

## Referenz-Code
- iOS: `Features/Map/ElementDetailSheet.swift`, `ElementStatsViews.swift`, `Core/Analysis/ElementStats.swift`,
  `Core/Domain/ElementFacts.swift`, `Core/Analysis/PisteProfile.swift`, `Features/Map/PisteProfileSection.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `app/.../features/element/ElementDetailScreen.kt`
