# Sync-Stand iOS ⇄ Android

Hier steht, bis zu welchem Commit die eine App die Änderungen der anderen übernommen hat.
Ablauf: siehe [`CLAUDE.md`](CLAUDE.md) → „Sync“. Was fehlt, zeigt `scripts/sync-status.sh android` bzw. `… ios`.

**Sync-Punkt** = der letzte Commit der Quellplattform, der vollständig erledigt ist (übernommen oder bewusst
ausgelassen). Alles danach unter `ios/` bzw. `android/` ist noch offen.

## Versionsnummern (Gregs Wunsch vom 23.12.2026)

Android trägt **dieselbe Version und Buildnummer wie iOS**, damit man die Stände vergleichen kann:

- Beim Sync bekommt jeder Android-Commit die Nummern des iOS-Commits, den er übernimmt (z. B. iOS 4.4, Build 39 →
  Android 4.4, Build 39). Nach dem Sync steht Android auf den Nummern des Sync-Punkts.
- Reine Android-Änderungen zwischen zwei Syncs (Fehlerbehebungen) zählen nur `PATCH` hoch: Anzeige „4.4 (Build 39.1)“.
  Der nächste Sync setzt `PATCH` wieder auf 0.
- `versionCode` = Build × 100 + PATCH (Build 39 → 3900, 39.1 → 3901). So ist jedes Update größer als das vorige, auch
  gegenüber den alten Android-Nummern bis Build 31, und die App muss nie deinstalliert werden.
- iOS zählt weiter selbst (`ios/CLAUDE.md`); iOS übernimmt keine Android-Nummern.

## Aktuelle Sync-Punkte

| Richtung | Sync-Punkt | Stand Quelle | Stand Ziel | Bemerkung |
|---|---|---|---|---|
| iOS → Android | `25d50e9` | iOS 4.92 (Build 141) | Android 4.92 (Build 141) | Alles bis iOS 4.92, gleiche Nummern auf beiden. Offen: Sensor-Labor, Replay-Diagnose, Navi-Start per Tipp auf die Karte (siehe unten). |
| Android → iOS | `e883904` | Android 4.90 (Build 139) | iOS 4.90 (Build 139) | Alles außer dem Snowboard-Kurs. iOS ist nur zum Teil in der Cloud gebaut, die ganze App muss noch am Mac laufen. |

<!-- Maschinenlesbar für scripts/sync-status.sh. Beim Sync hier den vollen Commit eintragen. -->
<!-- sync-point ios->android: 25d50e9773231ed33a08c7cce60cba3a1da7d935 -->
<!-- sync-point android->ios: e8839049e3082c683e4d7fdab2eaeedb7d35a006 -->

## Offen (bei einem Teil-Sync bekannt, aber noch nicht übernommen)

| Funktion | Richtung | Stand |
|---|---|---|
| Sensor-Labor (`ios/Skitracker/Features/SensorLab/`) | iOS → Android | Einzelsensoren mit Kurven und CSV-Export, reines Entwickler-Werkzeug. Bei Bedarf nachziehen. |
| Replay-Diagnose (`ios/Skitracker/Features/Debug/SensorDebugView.swift`) | iOS → Android | Replays lassen sich über den Testmodus abspielen; die eigene Diagnose-Ansicht fehlt. |
| Navi-Start per Tipp auf die Karte (iOS 4.2, `559df90`) | iOS → Android | Android wählt den Start aus einer Liste (Stationen, Piste oben, Hütte). Der Tipp auf die Karte öffnet dort das Pisten-Blatt. |
| Tafel klein, solange das Kartenmenü offen ist (Android 4.90, Build 139.1) | Android → iOS | Auf iOS liegt das Menü noch über der Tafel (`TodayView.swift`, `MapMenu.swift`). |
| Heller Verlauf unter der Statusleiste auf „Heute“ (Android 4.90, Build 139.2) | Android → iOS | Auch auf iOS reicht die Karte bis ganz oben (`TodayView.swift`), Ortsnamen können dort hinter Uhrzeit und Empfang stehen. |
| „Kein Weg zu … gefunden“ nennt das Ziel (Android 4.90, Build 139.1) | Android → iOS | `MountainView.swift`, bisher nur „Kein Weg gefunden“. |
| Restaurantliste mit Speisekarten (Android 4.90, `81044b3`) | Android → iOS | Nur auf Android gebaut, Greg hat über iOS noch nicht entschieden. |
| Snowboard lernen (`docs/features/learn-snowboard.md`, `95e6321` bis `e4b5a58`) | Android → iOS | Bleibt vorerst nur auf Android (Gregs Entscheidung vom 26.12.2026). Kommt auf iOS, wenn er es sagt. |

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
