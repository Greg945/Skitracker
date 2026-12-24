# Signatur-Ablauf (nur iOS)

**Stand:** iOS ✅ seit 1.0 · Android ➖ nicht nötig

## Was es tut
Warnt, bevor die 7-Tage-Signatur der kostenlosen Apple-ID abläuft.

## Verhalten
- Banner auf Heute ab 2 Tagen vorher, Mitteilung am Vortag 18 Uhr, Datum in Einstellungen → Info.

## Erneuern am iPhone mit SideStore (seit 24.12.2026, Gregs Weg)
- Alle 5 bis 6 Tage: WLAN an, LocalDevVPN verbinden, SideStore → My Apps → Refresh All. Ohne Computer. Geprüft mit
  SideStore 0.7.0 auf iOS 27.2.1.
- Updates: „Installieren“ in den Skitracker-Einstellungen. SideStore vorher öffnen: Beim Kaltstart ging der Link verloren.
- Bei der Frage nach Erweiterungen „Keep App Extensions (Register App ID for Each Extension)“ wählen.
- LocalDevVPN ist seit Dezember 2026 nicht mehr im App Store. Höchstens 3 Apps mit kostenloser Signatur, auch der
  UI-Test-Runner zählt mit.

## Automatisch erneuern über den Mac (Dienst entfernt am 24.12.2026)
Gilt nur für eine per Xcode installierte App und nur, wenn der Dienst mit `--install` eingerichtet ist.

`ios/Tools/renew_signature.sh` läuft als Hintergrund-Dienst (launchd, alle 30 Minuten) und erneuert die Signatur etwa einmal
am Tag, damit immer fast die vollen 7 Tage übrig sind.
- **Voraussetzung:** Mac an und angemeldet, iPhone per Kabel oder im selben WLAN erreichbar. Ohne Mac geht es nicht.
- **Wann:** nachts (0 bis 8 Uhr) ab 20 Stunden nach dem letzten Mal, sonst ab 26 Stunden. Sofort per Doppelklick auf
  „Signatur erneuern“ auf dem Schreibtisch.
- **Was:** baut den Stand von `main` in einem eigenen Klon (`~/.skitracker-local/renew`), holt neue Profile, sichert die App-Daten
  (die letzten 5 Sicherungen bleiben), installiert über die vorhandene App und vergleicht danach Skitage und Abfahrten.
- **Wartet**, solange ein Skitag läuft, ein anderer Xcode-Build läuft oder ein Test-Build am iPhone ist, der neuer als `main`
  sein könnte (höchstens 3 Tage).
- **Meldet sich** am Mac, wenn es klappt, und bei Fehlern, sobald weniger als 3 Tage übrig sind.
- Einrichten, Stand, Entfernen: `--install`, `--status`, `--uninstall`. Nach Änderungen am Skript `--install` wiederholen.

## Referenz-Code
- iOS: `Core/System/ProvisioningProfile.swift`, `Infrastructure/System/SignatureService.swift`
- Mac: `ios/Tools/renew_signature.sh`

## Plattform-Unterschiede
Android-APKs laufen unbegrenzt. Nicht portieren.
