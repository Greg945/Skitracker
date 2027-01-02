# Offene Lifte und Pisten, Lawinenstufe

**Stand:** iOS ✅ seit 4.0 · Android ✅ seit 0.8 (Build 27), blasse Karte seit 4.63

## Was es tut
Sagt, was heute offen ist und wie hoch die Lawinengefahr ist.

## Verhalten
- Berg → **Übersicht**, ganz oben: „44 von 46 Lifte offen“, „53 von 64 Pisten offen“ mit Uhrzeit des Stands. Antippen zeigt,
  was zu ist, und die Betriebszeiten der offenen Lifte, gleiche Zeiten zusammengefasst (seit 4.84).
- Berg → Pisten & Lifte → „Alle Pisten“: Eine noch nicht gefahrene Piste, die heute zu ist, zeigt „zu“ (seit 4.84).
- Karte: geschlossene Pisten und Lifte sind blass gezeichnet. Navi: plant nicht über Geschlossenes. Pisten-/Lift-Blatt:
  „Heute offen“ bzw. „Heute geschlossen“ mit Betriebszeit.
- **Quelle** ist die öffentliche Seite „Open facilities“ auf ischgl.com (keine Schnittstelle). Gelesen werden Nummer,
  offen/geschlossen und Betriebszeit. Passt die Seite nicht mehr zum erwarteten Aufbau, gibt es **keinen** Stand statt
  eines falschen.
- Lädt nur, wenn eine Ansicht danach fragt oder die App mit „Heute“ bzw. laufender Navi wieder geöffnet wird (seit 4.65), höchstens alle 15 min (nach einem Fehler nach 60 s wieder). Kein Abruf im
  Hintergrund. Ohne Netz bleibt der letzte Stand mit Uhrzeit stehen; nach 3 h heißt er „nicht mehr aktuell“ und zählt
  nicht mehr für Karte und Navi.
- **Lawinenstufe** für die Region Silvretta Ost (AT-07-12) aus dem Lagebericht der Euregio: höchste Stufe, bei
  Höhengrenze beide, mit Link zum Bericht. Nur solange der Bericht gilt.
- Beide Abfragen schicken nichts über den Nutzer mit, auch keinen Standort.
- Übliche Betriebszeiten liegen als `<id>.hours.json` im Paket (Format in `../formats.md`), damit der Heimweg auch
  ohne Netz rechnet.

## Lizenz
Lagebericht: CC BY 4.0, „Lawinenwarndienst des Landes Tirol“ steht unter Quellen und Lizenzen, die Zeile selbst führt zum Bericht. ischgl.com wird als Quelle genannt,
ohne Gewähr.

## Referenz-Code
- iOS: `Core/Status/` (`ResortStatus`, `ResortStatusParser`, `AvalancheBulletin`), `Services/ResortStatusService.swift`,
  `Features/Mountain/MountainStatusViews.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/status/` (`ResortStatus.kt`, `StatusServices.kt`), `app/.../features/mountain/StatusViews.kt`

## Plattform-Unterschiede
Android: Was zu ist, steht in einem Dialog statt auf einer eigenen Seite.

## Tests
iOS `StatusTests`, Android `StatusTest` mit nachgebauter Seite. Gegen die echte Seite geprüft am 23.12.2026: 46 Lifte, 64 Pisten, alle Liftnummern
passen zum Paket. UI-Test-Argument `-statusSample`.
