# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `facb3f9` | iOS 2.0 (Build 9) | Android 0.2 (Build 4) | Erster Sync: komplette Portierung. Zwei Entwickler-Werkzeuge offen (siehe unten). |
| Android → iOS | `facb3f9` | – | – | Startpunkt: Android-Grundgerüst, nichts zu übernehmen. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: facb3f9467824d96f0f3f60b00cd5ebaf8fa3533 -->
<!-- sync-point android->ios: facb3f9467824d96f0f3f60b00cd5ebaf8fa3533 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

| Funktion | Richtung | Stand |
|---|---|---|
| Sensor-Labor (`ios/Skitracker/Features/SensorLab/`) | iOS → Android | Einzelsensoren mit Kurven und CSV-Export, reines Entwickler-Werkzeug. Bei Bedarf nachziehen. |
| Replay-Diagnose (`ios/Skitracker/Features/Debug/SensorDebugView.swift`) | iOS → Android | Replays lassen sich über den Testmodus abspielen; die eigene Diagnose-Ansicht fehlt. |
| **Formatänderung** Trackpunkte v4/v5 (iOS 3.1, `docs/formats.md`) | iOS → Android | Höhenquelle und GPS-Höhe je Punkt. Android muss v4/v5 lesen, sonst lassen sich iOS-Backups ab 3.1 nicht importieren. Zusammen mit [Höhe und Barometer-Prüfung](docs/features/altitude.md) übernehmen. |

## Bewusst nicht übernommen

| Funktion / Commit | Von → Nach | Grund |
|---|---|---|
| Signatur-Ablauf (`docs/features/signature-expiry.md`) | iOS → Android | Gibt es auf Android nicht, APKs laufen unbegrenzt. |
| Bewegungs-Coprozessor (`CMMotionActivity`) | iOS → Android | Kein Gegenstück ohne Play-Dienste; Erkennung kommt ohne Aktivitäts-Ereignisse aus. |
| Absolute Höhe (`CMAltimeter` absolut) | iOS → Android | Gibt es auf Android nicht; Höhe aus GPS (Geoid-korrigiert) und Barometer. |
| Siri / App Intents | iOS → Android | Ersetzt durch App Shortcuts (`shortcuts.xml`). |
| Auto-Start „Direkt starten“ | iOS → Android | Android erlaubt keinen Start eines Standort-Dienstes aus dem Hintergrund; es kommt immer die Mitteilung. |

## Verlauf

| Datum | Richtung | Bis Commit | Versionen danach | Inhalt |
|---|---|---|---|---|
| 18.12.2026 | – | `facb3f9` | iOS 2.0 (9), Android 0.1 (1) | Repo aufgeteilt in `ios/` und `android/`, Sync-System eingerichtet. |
| 18.12.2026 | iOS → Android | `facb3f9` | iOS 2.0 (9), Android 0.2 (4) | Erster Sync: komplette Portierung (Kernlogik mit Tests, alle Bildschirme). Offen: Sensor-Labor, Replay-Diagnose. Noch nicht auf dem Gerät getestet. |
