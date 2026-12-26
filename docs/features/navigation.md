# Navigation auf der Piste

**Stand:** iOS ✅ seit 3.0, Ansagen und Ziele bei Freunden seit 4.0, Startort wählen seit 4.2, Runde über neue Pisten seit 4.24 · Android ✅ seit 0.4 (Build 11), Ansagen, Hütten/WCs, Heimweg und Umfahren von Geschlossenem seit 0.8 (Build 27), Ziele bei Freunden (Hinführen) seit 1.0, Startort seit 4.2 (Build 36, ohne Punkt auf der Karte), Runde über neue Pisten seit 4.24 (Build 61, mit dem Farbfix von iOS 4.80)

## Was es tut
Plant eine Route zu einem Lift oder einer Piste („Turn-by-turn“ wie bei Nieve) und führt unterwegs auf Heute:
„in 320 m · Links auf Piste 14“, „Nimm den Lift Idjochbahn“.

## Verhalten
- Berg → **Navi**: Können wählen (**Nur blau** / **Bis rot** / **Alle**, Standard „Bis rot“, gespeichert), Ziel aus
  allen Liften und nummerierten Pisten wählen oder suchen. Lift = Talstation, Piste = ihr oberster Punkt.
- Start: eigener Standort, wenn er im Skigebiet liegt; sonst die Bergstation der Silvrettabahn (Idalp) mit Hinweis.
- **Startort wählen** (seit iOS 4.2): Zeile „Start“ antippen → „Mein Standort“ (Standard), Punkt auf der Karte (springt auf die
  nächste Piste oder Station, höchstens 500 m), Tal- oder Bergstation eines Lifts, oben an einer Piste, Hütte. Suche über
  alles. Eine offene Vorschau wird neu geplant. Die Wahl gilt bis zum Beenden der App. Unterwegs zählt immer der echte
  Standort: Ist man im Skigebiet, aber nicht am gewählten Start, plant die Führung ab dort neu; ein Hinweis sagt das.
- **Suche** (seit 4.84, `GoalSearch`): Eine genau getroffene Nummer steht zuerst („1“ zeigt Piste 1 vor 1a, 11 und 21), dann Wörter, die so
  beginnen, dann der Rest. Umlaut-Punkte und Groß/klein sind egal. Ohne Treffer steht ein Hinweis, ein Kreuz löscht den Text.
- **Zuletzt** (seit 4.84): die letzten drei gestarteten Ziele (Lift, Piste, Hütte) über der Liste. Gemerkt werden acht, nur auf dem Handy; Runden
  zählen nicht, Ziele bei Freunden erscheinen dort nicht.
- Vorschau: Karte mit der Route (Mint mit Tinte-Rand), Zeit, Strecke, Lifte, Schritte mit Richtung (links/rechts/
  geradeaus aus dem Kurs, Schwelle 30°), „Los geht's“ springt zu Heute.
- Routenplanung offline: Graph aus allen Pisten (alle 20 m ein Knoten, **nur bergab**, Richtung aus den Höhen im
  Paket) und Liften (**nur Tal → Berg**). Übergänge zwischen Pisten bis 25 m (höchstens 3 m bergauf), Piste ↔
  Lift-Station bis 60 m (Gehen 1,2 m/s + 20 s). Kosten = Fahrzeit: Piste 25 km/h, Lift laut Plan (sonst 5 m/s).
  **Wartezeiten zählen nicht** (Gregs Entscheidung vom 20.12.2026). Kürzester Weg per Dijkstra.
- Schritte: gleiche Piste/gleicher Lift hintereinander = ein Schritt; Gehen unter 80 m und namenlose Verbindungen
  unter 250 m werden dem Schritt davor zugeschlagen.
- Unterwegs (nur im Vordergrund): Standort aus der Aufnahme, sonst vom Kompass. Leiste oben auf Heute mit nächstem
  Schritt, Restweg und aufklappbarer Schrittliste. Haptik bei jedem neuen Schritt und 100 m davor; mehr als 40 m
  neben der Route → Neuplanung (Warn-Vibration), nie während einer Liftfahrt. Bis iOS 4.22 galt man mitten im Lift als neben der Route
  und es wurde alle 8 s neu geplant (behoben in iOS 4.23 und Android 4.23). Unter 40 m Restweg: „Angekommen!“.
- **Ansagen** (seit iOS 4.0, Knopf „Ansagen sprechen“ in der Navi, Standard an): beim Start, 100 m vor und bei jedem Schritt, bei
  Neuplanung und am Ziel. Musik wird dabei leiser. Während einer Aufzeichnung auch bei gesperrtem iPhone.
- **Hütten** (seit iOS 4.1): eigene Liste neben Lifte und Pisten, die Suche geht über alles. „Nächste Hütte“ und
  „Nächstes WC“ planen zu jedem Ort und nehmen den schnellsten Weg, nicht die Luftlinie.
- **Ankunft und Betriebsschluss** (seit 4.73, `RouteTimetable`): Beginnt die Route am eigenen Standort, zeigen Vorschau und Leiste die
  Ankunftszeit (auf 5 min gerundet, reine Fahrzeit ohne Anstehen). Schließt ein Lift der Route oder der Ziellift, bevor man dort ist, steht dort eine
  Warnung mit beiden Uhrzeiten; „Knapp“ ab weniger als 5 min, wobei Pisten und Gehen dafür × 1,3 zählen. Wer schon im Lift sitzt, bekommt für ihn
  keine. Die Stimme sagt es einmal je Lift und Route, nach der laufenden Ansage (seit 4.74). Zeiten vom heutigen Stand, sonst aus dem Paket. Vor 7 und ab 17 Uhr nichts davon, da plant man für einen anderen Tag.
- In der Vorschau steht bei jeder Piste der Route ihr steilstes Stück (Prozent auf 100 m, nur der gefahrene Teil; seit 4.57).
- „Noch nicht gefahren“ (Fortschritt, schnellste neue Piste, Runde) zählt seit iOS 4.39 und Android 4.39 auch die Abfahrten des laufenden Skitags.
  Vorher galt eine neue Piste vom Vormittag bis zum Beenden als offen. Abzeichen zählen weiter nur fertige Tage.
- **Runde über neue Pisten** (seit iOS 4.24, `PisteTour`): „1 h“, „2 h“, „3 h“ in der Navi plant so viele noch nie gefahrene Pisten mit Nummer
  wie möglich in dieser reinen Fahrzeit (höchstens 12), nur offene und passend zum Können. Als Nächstes kommt immer die Piste, die mit
  Hinweg und Abfahrt am schnellsten gefahren ist. Beginnt sie am eigenen Standort, muss man nach jeder Piste noch heimkommen (Heimweg-Rechnung
  mit Betriebsschluss, Fahrzeit × 1,3; seit iOS 4.26, Android 4.26); was zu 60 % auf dem Weg liegt, zählt mit. Bei einer Neuplanung fallen Pisten weg, die
  mindestens halb gefahren sind, der Rest behält die Reihenfolge.
  Manche Pistennummern haben Abschnitte verschiedener Farbe (z. B. Piste 64: blau, ein Stück schwarz). Seit 4.80 (Android schon seit 4.24) fährt
  die Runde nur die Abschnitte, die zum Können passen; vorher zählte nur die Farbe des ersten, und „Nur blau“ konnte über Rot oder Schwarz führen.
- **Schnellste neue Piste** (Berg → Pisten & Lifte): seit iOS 4.24 nach Fahrzeit statt nach Luftlinie und passend zum Können.
- **Von der Karte aus** (seit 4.89): Piste, Lift, Restaurant oder WC antippen → „Hierhin navigieren“ (`map.md`, `element-detail.md`).
- **Weitere Ziele** (seit iOS 4.0): Freund auf der Karte, Treffpunkt der Crew, Heimweg. Ziel abseits der Piste = nächste
  Stelle im Netz.
- Geschlossene Pisten und Lifte (`resort-status.md`) werden umfahren, solange der Stand frisch ist. Schließt unterwegs etwas auf der weiteren Route (seit
  4.65), wird sofort neu geplant (im Lift erst nach dem Aussteigen) und angesagt: „Idjochbahn ist zu. Neue Route.“ Gibt es keinen anderen Weg,
  bleibt die alte Route, und die Leiste sagt es. Das Ziel selbst darf zu sein.
- Kein Weg (z. B. nur blau ins Tal): Hinweis „Kein Weg gefunden. Probier ein anderes Können.“
- **Außerhalb des Skigebiets** (z. B. daheim) bleibt die Anzeige stehen und es wird nicht neu geplant (seit Android 0.4, iOS 4.90).

## Referenz-Code
- iOS: `Core/Routing/SkiRouter.swift` (`SkiNetwork`, `SkiRoute`), `Core/Routing/NavigationOrigin.swift`,
  `Features/Mountain/StartPicker.swift`, `Services/NavigationService.swift`,
  `Features/Mountain/MountainView.swift` (`NavigatePage`, `RoutePreview`), `Features/Today/NavigationBanner.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/routing/` (`SkiRouter.kt`, `NavigationService.kt`), `app/.../features/mountain/MountainScreen.kt` (Navi), `app/.../features/today/NavigationBanner.kt`

## Plattform-Unterschiede
- Android: Startort aus einer Liste (Stationen, Piste oben, Hütten, mit Suche); einen Punkt auf der Karte antippen geht noch nicht.
- Android: Vibration über die Compose-Haptik (bei jedem neuen Schritt, kurz davor, stärker beim Neuplanen).
- Android: Ansagen mit der deutschen Stimme des Systems (TextToSpeech). In der Tasche läuft die Navi über den Herzschlag der
  Aufzeichnung (alle 3 s). Hütten stehen in der Suche statt in einer eigenen Liste.

Sonst keine. Braucht die Höhen je Punkt aus dem Skigebiets-Paket (`runs.geojson` hat sie als dritte Koordinate).

## Tests
`PlacesTests`: Hütten erreichbar, nächste = schnellste. `RoutingAndCrewTests`: Ischgl → Greitspitzlift nur blau, Pisten nur bergab, Fortschritt und Abweichung.
Startort: `PlacesTests` (Stationen, Pisten, Tippen auf die Karte), UI-Test `testNavigationStartPoint`.
UI-Test `testNewTabsCrewAndNavigation` (Route planen, starten, Leiste auf Heute).
