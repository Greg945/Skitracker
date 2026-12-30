# Sturz-Hinweis

**Stand:** iOS ✅ seit 1.0, Crew-Hinweis seit 4.0 · Android: siehe `README.md`, Zurückziehen beim Weiterfahren ✅ seit 0.7, Crew-Hinweis ✅

## Was es tut
Fragt nach einem möglichen Sturz „Alles in Ordnung?“ und bietet Notrufnummern und Standort-Teilen an.

## Verhalten
- Auslöser: ≥ 30 km/h → < 1 m/s innerhalb 3 s, danach 45 s innerhalb 15 m, nicht an einer Talstation (120 m).
  Seit iOS 4.21 (Android 4.21) brechen erst 3 Messungen in Folge mit Bewegung (> 2 m/s oder > 15 m) ab, denn im Liegen springen einzelne GPS-Werte.
  Mit Bewegungssensoren zusätzlich Stoß ≥ 1,5 g nötig.
- **Schlechtes oder ausgefallenes GPS** (seit 4.79): Wer auf dem Handy oder im Tiefschnee liegt, schirmt das GPS ab. Bis 4.78
  zählten nur Orte bis 30 m Genauigkeit, dann blieb der Hinweis aus. Jetzt zählen im Liegen auch Orte bis 60 m, mit um ihre Genauigkeit größerem
  Umkreis. Kommt 10 s gar kein Ort, läuft die Zeit mit dem Barometer weiter; ändert sich die Höhe um mehr als 8 m, wird gefahren und es gibt
  keinen Hinweis. Der Halt selbst zählt bis 60 m, wenn das Tempo auf 2 m/s genau ist, dann braucht es 30 km/h plus das Doppelte dieses Fehlers.
  Ohne Barometer (z. B. Redmi Note 10 Pro) und ohne GPS gibt es weiter keinen Hinweis. Geprüft mit nachgestellten Stürzen und 183 gestörten Replays ohne Fehlalarm (iOS).
- Braucht GPS-Punkte im Stand. Bis iOS 4.6 kamen in „Ausgewogen“ und „Akku-Sparer“ keine (Mindestabstand 5 bzw. 12 m), der Hinweis
  löste dort am echten Gerät praktisch nicht aus. Seit iOS 4.7 meldet das GPS in Fahrt in allen Vorlagen jede Messung.
- Blatt mit Ort in Worten, Pistenrettung, 112 / 140 / 1414 und Standort teilen (seit iOS 4.9 wie [Notfall](emergency.md)); im Hintergrund als Mitteilung.
- Fährt man ohne Antwort weiter (über 100 m vom Ort, 5 s lang mindestens 4 m/s), verschwindet der Hinweis von selbst, und
  die Freunde bekommen nichts (seit iOS 4.1, Build 33). Zu Fuß oder im Stand bleibt er stehen.
- Solange der Hinweis ohne Antwort offen ist, endet der Skitag nicht von selbst (seit iOS 4.41 und Android 4.41, höchstens 12 h): Der Auto-Stopp
  hielt einen Verletzten sonst für jemanden in der Pause, und mit dem Skitag endete auch die Position für die Freunde.
- Die Freunde sehen den Ort weiter, solange der Hinweis offen ist (seit iOS 4.42 und Android 4.42), auch wenn stundenlang kein neuer GPS-Punkt kommt:
  die letzte Ortung nach dem Sturz mit höchstens ± 30 m, sonst die Sturzstelle. Vorher endete das Teilen nach 2 h im Stillstand, und eine
  Stunde später verschwand der Sturz.
- Startet iOS die App neu, während der Hinweis offen ist, kommt er mit dem Skitag zurück und die Zeit zum Antworten läuft weiter (seit iOS 4.49
  und Android 4.49). Vorher waren Hinweis und Meldung an die Freunde weg.
- Schalter „Sturz-Hinweis“ (Standard an).
- **Freunden Bescheid geben** (seit iOS 4.0): Antwortet man 90 s lang nicht und teilt gerade seine Position mit Freunden,
  bekommen die anderen beim nächsten Abgleich „X hat um 14:05 abrupt angehalten und antwortet nicht“ mit Weg dorthin. „Mir geht's gut“ nimmt
  es zurück. Nur mit Netz auf beiden Seiten, ersetzt keinen Notruf; das steht auch so in der App.

## Referenz-Code
- iOS: `Core/Safety/FallDetector.swift`, `Features/Safety/FallAlertView.swift`, `Services/FallNotifier.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/safety/`, `app/.../features/safety/FallAlert.kt`, `app/.../services/Notifications.kt`

## Plattform-Unterschiede
Android: Hinweis als Mitteilung mit hoher Priorität und als Dialog in der App. „Standort teilen“ schickt einen
OpenStreetMap-Link statt eines Apple-Karten-Links.

## Tests
Kein Fehlalarm in den Replays; Weiterfahren nimmt den Hinweis zurück (`Phase7Tests`); UI-Test mit `-simulateFall`.
