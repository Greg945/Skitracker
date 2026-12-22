# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `5ffec5d` | iOS 3.5 (Build 28) | Android 0.6 (Build 23) | Live-Crew, Sonne, Pisten-Videos, Fusion, Höhe, Akku-Pläne, Navi, Crew, neues Design mit Heute-Tafel und Tagesdetail. Offen: Sensor-Labor, Replay-Diagnose (siehe unten). Kurvenlage geklärt (22.12.): kein Portierungsfehler, siehe `docs/features/sensor-fusion.md`. |
| Android → iOS | `facb3f9` | – | – | Startpunkt: Android-Grundgerüst, nichts zu übernehmen. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: 5ffec5d883663761bf806b9aaaada02b4159fd22 -->
<!-- sync-point android->ios: facb3f9467824d96f0f3f60b00cd5ebaf8fa3533 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

| Funktion | Richtung | Stand |
|---|---|---|
| Sensor-Labor (`ios/Skitracker/Features/SensorLab/`) | iOS → Android | Einzelsensoren mit Kurven und CSV-Export, reines Entwickler-Werkzeug. Bei Bedarf nachziehen. |
| Replay-Diagnose (`ios/Skitracker/Features/Debug/SensorDebugView.swift`) | iOS → Android | Replays lassen sich über den Testmodus abspielen; die eigene Diagnose-Ansicht fehlt. |

## Bewusst nicht übernommen

| Funktion / Commit | Von → Nach | Grund |
|---|---|---|
| Signatur-Ablauf (`docs/features/signature-expiry.md`) | iOS → Android | Gibt es auf Android nicht, APKs laufen unbegrenzt. |
| Bewegungs-Coprozessor (`CMMotionActivity`) | iOS → Android | Kein Gegenstück ohne Play-Dienste; Erkennung kommt ohne Aktivitäts-Ereignisse aus. |
| Absolute Höhe (`CMAltimeter` absolut) | iOS → Android | Gibt es auf Android nicht; Höhe aus GPS (Geoid-korrigiert) und Barometer. |
| Siri / App Intents | iOS → Android | Ersetzt durch App Shortcuts (`shortcuts.xml`). |
| Auto-Start „Direkt starten“ | iOS → Android | Android erlaubt keinen Start eines Standort-Dienstes aus dem Hintergrund; es kommt immer die Mitteilung. |
| LZFSE-Kompression der Rohdaten (`5eb03e8`) | iOS → Android | Gibt es auf Android nicht. Android schreibt die `.skimotion`-Blöcke unkomprimiert (Flag-Bit 0 aus, wie der iOS-Standard); komprimierte Blöcke von iOS kann Android nicht lesen. |
| Schrift SF Pro breit (`7899135`) | iOS → Android | Nur auf Apple-Geräten; Android nimmt die Systemschrift in ExtraBold/Black. |

## Gleichzeitig gebaut (beim nächsten Sync überspringen)

| Funktion | Commits | Bemerkung |
|---|---|---|
| Live-Crew (`docs/features/live-crew.md`) | `[server]`, `[ios]`, `[android]` „Add live crew …“ vom 23.12.2026 | Auf beiden Seiten vollständig (iOS 3.5, Android 0.5). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |

## Verlauf

| Datum | Richtung | Bis Commit | Versionen danach | Inhalt |
|---|---|---|---|---|
| 18.12.2026 | – | `facb3f9` | iOS 2.0 (9), Android 0.1 (1) | Repo aufgeteilt in `ios/` und `android/`, Sync-System eingerichtet. |
| 18.12.2026 | iOS → Android | `facb3f9` | iOS 2.0 (9), Android 0.2 (4) | Erster Sync: komplette Portierung (Kernlogik mit Tests, alle Bildschirme). Offen: Sensor-Labor, Replay-Diagnose. Noch nicht auf dem Gerät getestet. |
| 22.12.2026 | iOS → Android | `1a45f3d` | iOS 3.1 (21), Android 0.4 (12) | Zweiter Sync (12 iOS-Commits): Sensorpläne, IMU-Rohdaten, Sensorfusion je Abfahrt mit Schwüngen, Geländemodell, Akku-Messung und automatisch sparen, Höhe mit Barometer-Prüfung (Trackpunkte v4/v5), Redesign „Kobalt & Violett“ mit vier Tabs, Navi und Crew. Offen: Tagesdetail und Heute-Tafel im neuen Design, Fusions-A/B-Ansicht, Höhenquelle im Inspektor, Kurvenlage 3,08° am Mac prüfen. |
| 22.12.2026 | iOS → Android | `fd062ba` | iOS 3.1 (22), Android 0.4 (18) | Nachgezogen: Heute-Tafel und Tagesdetail im neuen Design, Fusion A/B, Höhenquelle im Inspektor (Build 13–17). Dazu iOS Build 22: im GPS-Modus zählen Pausen keine Höhenmeter, Moduswechsel ohne Sprung; Replay-Test mit blockiertem Barometer jetzt ≤ 10 % wie iOS. |
| 22.12.2026 | iOS → Android | `66062f2` | iOS 3.1 (23), Android 0.4 (19) | Fusionierte Bahn in gleichmäßigem 40-ms-Raster (Verfahren 5), Kurvenlage auf beiden höchstens 1,77° daneben. Nur `:core` getestet, App noch nicht gebaut. |
| 23.12.2026 | iOS → Android | `5ffec5d` | iOS 3.5 (28), Android 0.6 (23) | Gedächtnis für ein ausgefallenes Barometer, Schwungradius ohne Glättungsfehler (im Mittel +1,8 %, −0,24° wie iOS), Pisten-Videos, Sonne auf den Pisten mit Zeitregler. Live-Crew (`5ffec5d`) hatte Android schon (`91d92dd`, gleichzeitig gebaut). Nur `:core`-Tests und Build in der Cloud, noch nicht am Gerät. |
