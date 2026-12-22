# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `1a45f3d` | iOS 3.1 (Build 21) | Android 0.4 (Build 12) | Zweiter Sync: Fusion, Höhe, Akku-Pläne, Navi, Crew, neues Design. Tagesdetail/Heute-Tafel im neuen Design und Entwickler-Werkzeuge offen (siehe unten). |
| Android → iOS | `facb3f9` | – | – | Startpunkt: Android-Grundgerüst, nichts zu übernehmen. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: 1a45f3d26055e5d609e40c3224db8b4455e48fe3 -->
<!-- sync-point android->ios: facb3f9467824d96f0f3f60b00cd5ebaf8fa3533 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

| Funktion | Richtung | Stand |
|---|---|---|
| Sensor-Labor (`ios/Skitracker/Features/SensorLab/`) | iOS → Android | Einzelsensoren mit Kurven und CSV-Export, reines Entwickler-Werkzeug. Bei Bedarf nachziehen. |
| Replay-Diagnose (`ios/Skitracker/Features/Debug/SensorDebugView.swift`) | iOS → Android | Replays lassen sich über den Testmodus abspielen; die eigene Diagnose-Ansicht fehlt. |
| Tagesdetail im neuen Design (aus `7899135`) | iOS → Android | Karte bildschirmfüllend mit ziehbarem Blatt und Unter-Tabs Übersicht · Abfahrten · Schwünge · Sprünge · Gebiet, gewählte Abfahrt als Karte mit Höhenprofil. Android zeigt noch die Liste aus 2.x (mit Fusion und Schwüngen). |
| Heute-Tafel mit Unter-Tabs (aus `7899135`) | iOS → Android | Live · Fahrten · Technik als Unter-Tabs; Android klappt mit „Mehr“ auf. |
| Fusions-A/B-Vergleich (`FusionCompareView`, aus `7a6d576`) | iOS → Android | Logik da (`FusionComparison.kt`, `FusionService.compareVariants`), Ansicht fehlt. Entwickler-Werkzeug. |
| Höhenquelle im Sensor-Inspektor (aus `1a45f3d`) | iOS → Android | Barometer-Prüfung läuft auf Android; nur die Anzeige im Entwickler-Werkzeug fehlt. |
| Kurvenlage auf dem Fusions-Demo | iOS → Android | Android weicht bis 3,08° ab, iOS-Grenze ist 3°; der Android-Test erlaubt 3,5°. Am Mac prüfen, ob iOS mit denselben Daten genauso liegt, dann die Grenze angleichen oder den Unterschied suchen. |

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

## Verlauf

| Datum | Richtung | Bis Commit | Versionen danach | Inhalt |
|---|---|---|---|---|
| 18.12.2026 | – | `facb3f9` | iOS 2.0 (9), Android 0.1 (1) | Repo aufgeteilt in `ios/` und `android/`, Sync-System eingerichtet. |
| 18.12.2026 | iOS → Android | `facb3f9` | iOS 2.0 (9), Android 0.2 (4) | Erster Sync: komplette Portierung (Kernlogik mit Tests, alle Bildschirme). Offen: Sensor-Labor, Replay-Diagnose. Noch nicht auf dem Gerät getestet. |
| 22.12.2026 | iOS → Android | `1a45f3d` | iOS 3.1 (21), Android 0.4 (12) | Zweiter Sync (12 iOS-Commits): Sensorpläne, IMU-Rohdaten, Sensorfusion je Abfahrt mit Schwüngen, Geländemodell, Akku-Messung und automatisch sparen, Höhe mit Barometer-Prüfung (Trackpunkte v4/v5), Redesign „Kobalt & Violett“ mit vier Tabs, Navi und Crew. Offen: Tagesdetail und Heute-Tafel im neuen Design, Fusions-A/B-Ansicht, Höhenquelle im Inspektor, Kurvenlage 3,08° am Mac prüfen. |
