# Tempo am Sperrbildschirm

**Stand:** iOS ✅ seit 4.0 · Android ⏳

## Was es tut
Zeigt während eines Skitags auf dem Sperrbildschirm nur das Wichtigste: aktuelles Tempo und Höchsttempo.

## Verhalten
- Erscheint, sobald ein Skitag läuft und die App dabei sichtbar ist; verschwindet mit „Skitag beenden“.
- Inhalt: Auf der Piste / Im Lift / Pause, Tempo groß in ganzen km/h, Höchsttempo des Tages.
- Neuer Wert etwa alle 3 s. Kommt 90 s lang keiner, wird das Tempo grau und es steht „Kein neuer Wert“.
- Weggewischt heißt weg: Sie kommt an diesem Skitag nicht wieder.
- Schalter „Tempo am Sperrbildschirm“ in den Einstellungen (Standard an).
- Braucht kein Netz und keine zusätzlichen Sensoren.

## Referenz-Code
- iOS: `ios/Shared/SkiDayActivity.swift`, `ios/SkitrackerWidgets/`, `Services/LiveActivityService.swift`
- Android: `android/...` (noch nicht gebaut)

## Plattform-Unterschiede
- iOS: Live-Aktivität in einer App-Erweiterung (`com.greg.Skitracker.Widgets`). Ein normales Sperrbildschirm-Widget
  darf iOS nur selten erneuern und wäre für Tempo unbrauchbar. Entfernt ein Signier-Programm die Erweiterung, läuft die
  App ohne die Anzeige weiter.
- Android: Der Vordergrunddienst zeigt schon eine dauerhafte Mitteilung; dort gehören die zwei Werte hinein.

## Tests
Aussehen geprüft im Mac-Prüfstand. Offen am iPhone: wie oft iOS im Hintergrund wirklich erneuert, und ob die
Erweiterung das Signieren mit kostenloser Apple-ID übersteht.
