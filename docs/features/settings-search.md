# Einstellungen durchsuchen

**Stand:** iOS ✅ seit 4.5 (Build 41) · Android ✅ seit 4.5 (Build 41)

## Was es tut
Findet jede Einstellung über ein Suchfeld, auch auf Unterseiten.

## Verhalten
- Suchfeld oben in den Einstellungen, immer sichtbar. Leer = normale Ansicht.
- **Gruppen** (seit 4.83): Skitag, Nach der Abfahrt, Unterwegs, Freunde (nur iOS, seit 5.12), Daten und Karte, App. „Skitage sichern“ und „Entwickler“ (Sensoren, Testmodus, Diagnose) sind
  eigene Unterseiten. Ein verfügbares Update steht ganz oben, sonst nur eine Zeile unter „App“.
- Gesucht wird in Titel und Stichwörtern (z. B. „Batterie“ findet Genauigkeit & Akku, „Höhenmeter“ das Barometer). Groß/klein und
  Umlaut-Punkte sind egal; bei mehreren Wörtern müssen alle vorkommen. Treffer im Titel stehen oben.
- Einträge der Hauptseite erscheinen als echte Zeile und sind direkt bedienbar. Einträge von Unterseiten zeigen, wo sie stehen
  („Genauigkeit & Akku → Erweitert“), und öffnen die Seite.
- Ohne Treffer steht dort ein Hinweis. Geht ganz ohne Netz.
- Neue Einstellungen immer auch in `SettingsItem` eintragen, sonst findet die Suche sie nicht.

## Referenz-Code
- iOS: `Features/Settings/SettingsSearch.swift` (Liste und Suche), `SettingsView.swift` (`row(_:)`, `searchResults`)
- Android: `core/settings/SettingsSearch.kt`, `features/settings/SettingsScreen.kt` (`SearchResults`)

## Plattform-Unterschiede
Android: Aktionen der Hauptseite (Update, Backup, Version) führen als Treffer zurück auf die Hauptseite. Die Entwickler-Einträge
findet die Suche nur, wenn der Entwickler-Bereich eingeblendet ist (auf Android versteckt).

## Tests
`SettingsSearchTests` (Titel, Stichwörter, Umlaute, mehrere Wörter), UI-Test `testPowerSettingsAndLiveState`.
