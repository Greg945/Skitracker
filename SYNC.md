# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Versionsnummern (Gregs Wunsch vom 31.12.2026)

iPhone und Android zählen **eine gemeinsame Nummer**. Start: 5.04 (Build 153) auf beiden.

- **Nächste Nummer** = höchste Nummer **beider** Apps + 1, Version und Build immer zusammen: 5.04 (153) → 5.05 (154) → 5.06 (155),
  nach 5.99 kommt 6.00. Vor jeder Änderung mit `git pull` holen und in beiden Dateien nachsehen:
  `ios/Skitracker/App/AppVersion.swift` und `android/app/src/main/kotlin/com/greg/skitracker/app/AppVersion.kt`.
- **Kommt etwas auf beide Apps**, bekommen beide dieselbe Nummer, auch wenn es zwei Commits sind.
- **Kommt etwas nur auf eine App** (Funktion oder Fehlerbehebung), steigt nur diese. Die andere bleibt stehen und überspringt die Nummer:
  Android 5.05, danach iPhone 5.06 → das iPhone hatte nie eine 5.05.
- **Beim Sync** bekommt die Zielplattform auch die nächste gemeinsame Nummer, nicht die alte der Quelle. Nummern gehen nie zurück.
- Android: `versionCode` = Build × 100, `PATCH` bleibt 0. Das Etikett heißt weiter `android-<build>.0`, sonst finden installierte Versionen
  das Update nicht. Keine Patch-Nummern mehr (bis 143.20 zählten sie reine Android-Änderungen).
- `scripts/ci_release.py` prüft das vor dem Veröffentlichen und bricht ab, wenn die Nummern nicht zusammenpassen.

Gleiche Nummer heißt: gleichzeitig entstanden. Was einer App noch fehlt, zeigen die Sync-Punkte und `docs/features/README.md`.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `406128b` | iOS 4.94 (Build 143) | Android 4.94 (Build 143) | Alles übernommen oder bewusst ausgelassen. |
| Android → iOS | `f8eb1f2` | Android 4.94 (Build 143) | iOS 4.94 (Build 143) | Alles übernommen, auch Restaurants und Snowboard-Kurs. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: 406128b655899d47db133fece63bbb91d39b50d7 -->
<!-- sync-point android->ios: f8eb1f20b24be0c27b20a407db10f3941678acd6 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

Nichts (Stand 28.12.2026).

## Bewusst nicht übernommen

| Funktion / Commit | Von → Nach | Grund |
|---|---|---|
| Signatur-Ablauf (`docs/features/signature-expiry.md`) | iOS → Android | Gibt es auf Android nicht, APKs laufen unbegrenzt. |
| Bewegungs-Coprozessor (`CMMotionActivity`) | iOS → Android | Kein Gegenstück ohne Play-Dienste; Erkennung kommt ohne Aktivitäts-Ereignisse aus. |
| Absolute Höhe (`CMAltimeter` absolut) | iOS → Android | Gibt es auf Android nicht; Höhe aus GPS (Geoid-korrigiert) und Barometer. Auch im Sensor-Labor fehlt sie dort. |
| Siri / App Intents | iOS → Android | Ersetzt durch App Shortcuts (`shortcuts.xml`). |
| Auto-Start „Direkt starten“ | iOS → Android | Android erlaubt keinen Start eines Standort-Dienstes aus dem Hintergrund; es kommt immer die Mitteilung. |
| LZFSE-Kompression der Rohdaten (`5eb03e8`) | iOS → Android | Gibt es auf Android nicht. Android schreibt die `.skimotion`-Blöcke unkomprimiert (Flag-Bit 0 aus, wie der iOS-Standard); komprimierte Blöcke von iOS kann Android nicht lesen. |
| Schrift SF Pro breit (`7899135`) | iOS → Android | Nur auf Apple-Geräten; Android nimmt die Systemschrift in ExtraBold/Black. |
| Live Activity / Dynamic Island (iOS 4.0, `40b5b07`) | iOS → Android | Gibt es auf Android nicht; das Tempo steht in der laufenden Mitteilung (`lock-screen.md`). |
| App-Update direkt installieren (iOS 4.0) | iOS → Android | Ein APK lässt sich nur mit demselben Schlüssel über die alte App installieren; die Update-Prüfung öffnet deshalb nur den Download im Browser (`app-update.md`). |
| Geteiltes Xcode-Schema, UI-Tests (`06f18ef`, `18a78b6`) | iOS → Android | Nur Xcode. |
| Signatur automatisch erneuern (`6529d11`, `a1fe817`), Release-Skript (`008ca69`) | iOS → Android | Nur Mac und kostenlose Apple-ID; Android-APKs laufen unbegrenzt. |
| Replay-Liste im Testmodus sortiert (`559df90`) | iOS → Android | Reines Entwickler-Detail. |
| Siri-Teil von iOS 4.38 | iOS → Android | Siri gibt es auf Android nicht; der Rest ist übernommen. |
| Abstandsfilter in der App (`87e667d`, iOS 4.51) | iOS → Android | Umgeht, dass iOS die App im Hintergrund anhält. Android zeichnet mit einem Vordergrunddienst auf. |
| SideStore (`b2de9de`), Test-Checkliste (`e183875`) | iOS → Android | Nur für die iOS-Installation bzw. den iOS-Test. |
| Punkte „Signatur“ und „Bewegung & Fitness“ in „Startklar?“ (iOS 4.66) | iOS → Android | Gibt es auf Android nicht; dafür prüft Android die Akku-Optimierung. |
| Reine iOS-Darstellung (Kacheln der Live-Technik 4.20, Blatt-Stil 4.14) | iOS → Android | Android hat dafür eigene Bausteine, der Inhalt ist gleich. |
| Sterne in der Live-Aktivität (iOS 4.83, `7434f3b`) | iOS → Android | Android erlaubt an der dauerhaften Mitteilung höchstens drei Knöpfe. Dafür kommt eine eigene Mitteilung mit fünf Sternen (`piste-ratings.md`). |
| Live-Auswertung neben dem Hauptthread (iOS 4.85, `cb6a9f3`) | iOS → Android | Die Aufzeichnung läuft auf Android schon neben der Oberfläche. Die geteilte Live-Spur auf der Karte ist übernommen. |
| Pistenplan zeigte nur Himmel (iOS 4.83, `0f6d9cd`) | iOS → Android | Fehler von `UIScrollView`; der Plan auf Android passt sich von selbst ein. |
| Zeilenhöhen und Tage im Verlauf nur einmal rechnen (iOS 4.89, `34364ec`) | iOS → Android | Android merkt sich beides schon. Das Beenden im Hintergrund ist übernommen. |
| Umbau für Windows-Tests und Geräte ohne Barometer (`1fc76c4` zum Teil, `17addb1`) | Android → iOS | iOS hat für die GPS-Höhe eine eigene Schwelle (`VerticalTuning.gpsHysteresis`); der Rest betrifft nur Android und seine Tests. |

## Gleichzeitig gebaut (beim nächsten Sync überspringen)

| Funktion | Commits | Bemerkung |
|---|---|---|
| Live-Crew (`docs/features/live-crew.md`) | `[server]`, `[ios]`, `[android]` „Add live crew …“ vom 23.12.2026 | Auf beiden Seiten vollständig (iOS 3.5, Android 0.5). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |
| Messfehler: ungenaue GPS-Höhe, App-Neustart, höchster Punkt, Tempo ohne Doppler | `[android]` „Fix altitude and top speed errors …“ und `[ios]` „Fix altitude and top speed errors …“ vom 24.12.2026 | Auf beiden Seiten gleich (iOS 4.4 Build 40, Android 4.4 Build 39.1). |
| Unmögliche GPS-Werte (Ort, Tempo, Höhe) | `[android]` und `[ios]` „Ignore impossible GPS positions …“ vom 28.12.2026 | Auf beiden Seiten gleich (iOS 4.96 Build 145, Android 4.94 Build 143.1). Die Sync-Punkte bleiben stehen, weil Android den Strava-Export (iOS 4.95) noch nicht hat. |
| Überschriften ohne Strich und Symbol, eigenes Profilbild | `[android]` und `[ios]` „Plain page titles and profile photo“ vom 30.12.2026 | Auf beiden Seiten gleich (iOS 5.01 Build 150, Android 4.94 Build 143.15). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |
| Freunde statt Crews, kein doppelter Freund, Profilbild für Freunde (`docs/features/live-crew.md`) | `[server]`, `[android]` und `[ios]` „Replace crews with friends …“ vom 30.12.2026 | Auf beiden Seiten gleich (iOS 5.02 Build 151, Android 4.94 Build 143.16). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |
| Sonnige Pisten mit Wetter (`docs/features/sun.md`) | `[android]` und `[ios]` „Count weather for sunny pistes“ vom 31.12.2026 | Auf beiden Seiten gleich (iOS 5.03 Build 152, Android 4.94 Build 143.17). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |
| Gemeinsame Versionsnummer | `[android]` und `[ios]` „Share one version number …“ vom 31.12.2026 | Auf beiden Seiten 5.04 (Build 153). Die Sync-Punkte bleiben stehen, weil davor noch Offenes liegt. |

## Verlauf

| Datum | Richtung | Bis Commit | Versionen danach | Inhalt |
|---|---|---|---|---|
| 18.12.2026 | – | `facb3f9` | iOS 2.0 (9), Android 0.1 (1) | Repo aufgeteilt in `ios/` und `android/`, Sync-System eingerichtet. |
| 18.12.2026 | iOS → Android | `facb3f9` | iOS 2.0 (9), Android 0.2 (4) | Erster Sync: komplette Portierung (Kernlogik mit Tests, alle Bildschirme). Offen: Sensor-Labor, Replay-Diagnose. Noch nicht auf dem Gerät getestet. |
| 22.12.2026 | iOS → Android | `1a45f3d` | iOS 3.1 (21), Android 0.4 (12) | Zweiter Sync (12 iOS-Commits): Sensorpläne, IMU-Rohdaten, Sensorfusion je Abfahrt mit Schwüngen, Geländemodell, Akku-Messung und automatisch sparen, Höhe mit Barometer-Prüfung (Trackpunkte v4/v5), Redesign „Kobalt & Violett“ mit vier Tabs, Navi und Crew. Offen: Tagesdetail und Heute-Tafel im neuen Design, Fusions-A/B-Ansicht, Höhenquelle im Inspektor, Kurvenlage 3,08° am Mac prüfen. |
| 22.12.2026 | iOS → Android | `fd062ba` | iOS 3.1 (22), Android 0.4 (18) | Nachgezogen: Heute-Tafel und Tagesdetail im neuen Design, Fusion A/B, Höhenquelle im Inspektor (Build 13–17). Dazu iOS Build 22: im GPS-Modus zählen Pausen keine Höhenmeter, Moduswechsel ohne Sprung; Replay-Test mit blockiertem Barometer jetzt ≤ 10 % wie iOS. |
| 22.12.2026 | iOS → Android | `66062f2` | iOS 3.1 (23), Android 0.4 (19) | Fusionierte Bahn in gleichmäßigem 40-ms-Raster (Verfahren 5), Kurvenlage auf beiden höchstens 1,77° daneben. Nur `:core` getestet, App noch nicht gebaut. |
| 23.12.2026 | iOS → Android | `5ffec5d` | iOS 3.5 (28), Android 0.6 (23) | Gedächtnis für ein ausgefallenes Barometer, Schwungradius ohne Glättungsfehler (im Mittel +1,8 %, −0,24° wie iOS), Pisten-Videos, Sonne auf den Pisten mit Zeitregler. Live-Crew (`5ffec5d`) hatte Android schon (`91d92dd`, gleichzeitig gebaut). Nur `:core`-Tests und Build in der Cloud, noch nicht am Gerät. |
| 23.12.2026 | iOS → Android | `18a78b6` | iOS 4.1 (35), Android 1.1 (31) | Siebter Sync (7 iOS-Commits, 4.0 und 4.1): Tag korrigieren, Sturz-Erholung, Winter, Lift- und Pistenstatus, Lawinenstufe, Heimweg mit Erinnerung, Navi zu Hütten und WC mit Ansagen, Stundenwetter, Bestzeit-Vergleich, automatisches Backup, Update-Prüfung, Tempo in der Mitteilung, Crew-Treffpunkt und Sturz-Hinweis, Aufbau wie iOS 4.0 mit Rückblick. Nur `:core`-Tests und Build in der Cloud, noch nicht am Gerät. |
| 23.12.2026 | iOS → Android | `a38f06c` | iOS 4.4 (39), Android 4.4 (39) | Achter Sync (6 iOS-Commits, 4.2 bis 4.4): Vollbild auf Heute, Navi-Start frei wählbar, Update-Suche immer aktuell, Freundes-Profile mit Werten statt Crew-Karten, App-Symbol, Schalter „Barometer benutzen“, Funkloch im Lift, Live-Zählung mit GPS-Höhe. Ab jetzt gleiche Versionsnummern wie iOS (versionCode = Build × 100). `:core`-Tests (171) und Build in der Cloud. |
| 25.12.2026 | iOS → Android | `ed644ae` | iOS 4.81 (121), Android 4.81 (121) | Neunter Sync (iOS 4.5 bis 4.81), je Funktion ein Commit. Zuletzt: „Startklar?“, GPX-Import, Aufzeichnung bei schlechtem GPS, Ankunftszeit und Betriebsschluss in der Navi, Piste und Lift gerade jetzt, Schlange in Schritten, Sturz-Hinweis ohne GPS. `:core`-Tests (296, 1 übersprungen) und Build in der Cloud; bis 4.23 am Redmi installiert, alles danach noch nicht am Gerät. |
| 25.12.2026 | iOS → Android | `b2bcd79` | iOS 4.85 (133), Android 4.85 (133) | Zehnter Sync (iOS 4.82 bis 4.85): Pisten bewerten mit Crew-Abgleich, Sterne gleich nach der Abfahrt, aufgeräumte Seiten und Einstellungen, Zielsuche mit letzten Zielen, Skitage nach Monaten, neue Sprung-Erkennung mit den längsten Sprüngen des Tages, Zeiten mit Einheit, ein Höchsttempo überall. `:core`-Tests (331, 1 übersprungen) und Build in der Cloud, noch nicht am Gerät. |
| 26.12.2026 | beide | `fc9ef60` / `e883904` | iOS 4.90 (139), Android 4.90 (139) | Elfter Sync, zum ersten Mal in beide Richtungen. Android: Farben „Plakat 1936“ mit Verläufen, App-Symbol, Restaurants und WCs auf der Karte, Kartenmenü, „Hierhin navigieren“, Beenden im Hintergrund. iOS: Strecke gegen die Luftlinie, Gehmodus ohne GPS-Drosselung, Warnung bei altem Notfall-Standort, Navi ignoriert Orte außerhalb des Skigebiets. Android: `:core`-Tests (350, 1 übersprungen) und Build in der Cloud, noch nicht am Gerät. iOS: Rechenkern in der Cloud getestet (87 Tests), App noch nicht gebaut. |
| 26.12.2026 | iOS → Android | `47f86d3` | iOS 4.91 (140), Android 4.91 (140) | Auf beiden gleichzeitig gebaut: Bestzeit und Durchschnitte einer Piste nur aus Fahrten über mindestens 80 % ihrer längsten durchgehenden Abfahrt. |
| 26.12.2026 | iOS → Android | `25d50e9` | iOS 4.92 (141), Android 4.92 (141) | Auf beiden gleichzeitig gebaut: Länge, Höhe, Gefälle und Fahrzeit einer Piste von der längsten durchgehenden Abfahrt. Nur Android: „Pisten & Lifte“ merkt sich die Stelle (iOS braucht das nicht, das Blatt liegt über der Liste). |
| 28.12.2026 | beide | `80473e3` / `75a9ade` | iOS 4.93 (142), Android 4.93 (142) | Zwölfter Sync, in beide Richtungen, damit beide Apps alles können (Gregs Wunsch). iOS: Restaurants mit Speisekarten, Snowboard-Kurs, kleine Tafel bei offenem Kartenmenü, Verlauf unter der Statusleiste, „Kein Weg zu …“. Android: Navi-Start per Tipp auf die Karte, Standort-Knopf im Pistenplan, leisere Musik bei Ansagen, Sensor-Labor, Replay-Diagnose. iOS: alle Unit-Tests am iPhone grün, neue Seiten dort gezeichnet. Android: `:core`-Tests (370, 1 übersprungen) und Build am Mac, neue Ansichten noch nicht am Gerät. |
| 28.12.2026 | beide | `406128b` / `f8eb1f2` | iOS 4.94 (143), Android 4.94 (143) | Auf beiden gleichzeitig gebaut: Vollbild zeigt nur Karte oder Pistenplan und ein Kreuz zum Schließen. |
