# Tempo am Sperrbildschirm

**Stand:** iOS ✅ seit 4.0 · Android ✅ seit 0.9 (Build 28), als dauerhafte Mitteilung

## Was es tut
Zeigt während eines Skitags auf dem Sperrbildschirm nur das Wichtigste: aktuelles Tempo und Höchsttempo.

## Verhalten
- Erscheint, sobald ein Skitag läuft und die App dabei sichtbar ist; verschwindet mit „Skitag beenden“.
- Inhalt: Auf der Piste / Im Lift / Pause, Tempo groß in ganzen km/h, Höchsttempo des Tages.
- Auf der Piste neuer Wert etwa alle 3 s, wenn sich das Tempo um mindestens 2 km/h ändert; im Lift und in der Pause höchstens
  alle 20 s. Wechsel und neues Höchsttempo sofort. So bleibt die App unter der Grenze, ab der iOS drosselt (seit Build 32).
- iOS beendet solche Anzeigen nach etwa 8 Stunden. Öffnet man die App nach mehr als 4 Stunden, beginnt sie von selbst neu.
- Kommt 90 s lang keiner, wird das Tempo grau und es steht „Kein neuer Wert“.
- Nach einer Abfahrt stehen darunter Sterne für die eben gefahrene Piste, ein Tipp bewertet sie (seit iOS 4.83, `piste-ratings.md`).
- Weggewischt heißt weg: Sie kommt an diesem Skitag nicht wieder.
- Schalter „Tempo am Sperrbildschirm“ in den Einstellungen (Standard an).
- Braucht kein Netz und keine zusätzlichen Sensoren.

## Referenz-Code
- iOS: `ios/Shared/SkiDayActivity.swift`, `ios/SkitrackerWidgets/`, `Services/LiveActivityService.swift`,
  `Core/Tracking/LockScreenPace.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/DayEdits.kt` (`LockScreenPace`), `TrackingSession.paceValue`, `app/.../services/TrackingForegroundService.kt`

## Plattform-Unterschiede
- iOS: Live-Aktivität in einer App-Erweiterung (`com.greg.Skitracker.Widgets`). Ein normales Sperrbildschirm-Widget
  darf iOS nur selten erneuern und wäre für Tempo unbrauchbar. Entfernt ein Signier-Programm die Erweiterung, läuft die
  App ohne die Anzeige weiter.
- Android: Der Vordergrunddienst zeigt schon eine dauerhafte Mitteilung; dort stehen die zwei Werte im Titel („42 km/h · Spitze 68 km/h“),
  darunter Piste/Lift/Pause, Abfahrten und Höhenmeter. Kein eigener Schalter und kein Wegwischen: Die Mitteilung gehört zur
  Aufzeichnung. Ob sie auf dem Sperrbildschirm steht, regelt Android (Einstellungen → Mitteilungen).

## Tests
`LockScreenPaceTests`: Takt auf Piste, im Lift und in der Pause. UI-Test `testLockScreenShowsSpeed` liest die Anzeige
in der Mitteilungszentrale: Am iPhone 14 (iOS 27.2.1, 23.12.2026) kam mit Replay etwa alle 3 s ein neuer Wert. Per Xcode mit
kostenloser Apple-ID signiert läuft die Erweiterung. Offen: Takt über Stunden mit gesperrtem Bildschirm in der Tasche und ob
Sideloadly/SideStore die Erweiterung behalten.
