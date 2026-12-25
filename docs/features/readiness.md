# Startklar?

**Stand:** iOS ✅ seit 4.66 · Android ✅ seit 4.66

## Was es tut
Prüft am Abend davor, ob ein Skitag vollständig aufgezeichnet würde, und sagt, was fehlt und wo man es ändert.

## Verhalten
- Einstellungen → Skitag → „Startklar?“. Rechnet beim Öffnen und nach jeder Rückkehr in die App neu, alles ohne Netz.
- Zehn Punkte, Probleme zuerst, dann Hinweise; Erledigtes ist unter „In Ordnung“ zugeklappt (seit iOS 4.83). Das Schlechteste bestimmt die Überschrift: „Noch nicht startklar“ nur bei einem Problem.
- **Probleme:** Standort abgelehnt oder ungenau, Testmodus (Replay oder Gehen) an, unter 100 MB frei, Karte oder Datenbank fehlt, Signatur läuft heute oder
  morgen ab.
- **Hinweise:** Standort noch nicht gefragt, unter 300 MB frei, Signatur noch 2 Tage, Akku unter 70 % oder Stromsparmodus (nicht beim Laden), Mitteilungen aus,
  „Bewegung & Fitness“ abgelehnt, kein Neustart nach Abbruch (Standort nicht „Immer“), lange keine Kopie der Skitage außerhalb der App.
- Unbekannte Werte (Speicher, Akku, Signatur) gelten als in Ordnung.
- Ein Knopf öffnet die iOS-Einstellungen von Skitracker.

## Referenz-Code
- iOS: `Core/Safety/ReadinessCheck.swift` (Regeln), `Features/Settings/ReadinessView.swift`
- Android: `core/safety/ReadinessCheck.kt`, `features/settings/ReadinessScreen.kt`

## Plattform-Unterschiede
Signatur und „Bewegung & Fitness“ nur iOS. Android hat neun Punkte, dafür mit der Akku-Optimierung (Hinweis, wenn Android die App zum Stromsparen
beenden darf, mit eigenem Knopf). Xiaomis „Autostart“ lässt sich nicht abfragen und steht nur im Text. „Noch nicht gefragt“ kann Android nicht von
„abgelehnt“ unterscheiden, beides ist ein Problem.

## Tests
`ReadinessCheckTests`
