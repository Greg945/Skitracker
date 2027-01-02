# CLAUDE.md – Skitracker iOS

> Dieses Dokument gilt für die **iOS-App in `ios/`**. Alle Pfade unten sind relativ zu `ios/`
> (Befehle wie `xcodebuild` und `Tools/build_ipa.sh` also aus `ios/` heraus starten).
> Für das ganze Repo (iOS + Android, Sync-Ablauf) gilt zusätzlich die [`CLAUDE.md`](../CLAUDE.md) im Hauptordner.

Ski-Tracking-App fürs iPhone. Zeichnet Skitage im Hintergrund auf, erkennt jede Abfahrt und
Liftfahrt, ordnet sie den Pisten und Liften zu und zeigt alles auf einer interaktiven Karte
(erstes Skigebiet: Silvretta Arena Ischgl–Samnaun).

**Der ausführliche Plan steht in [`Docs/PLAN.md`](Docs/PLAN.md). Vor größeren Änderungen lesen.**

Sprache: Mit Greg auf Deutsch sprechen. Code, Bezeichner und Commit-Messages auf Englisch.
Texte in der App auf Deutsch über `Localizable.xcstrings`.

## Rahmenbedingungen (nicht verhandelbar)

- Zielgerät: **iPhone 14 (kein Pro) mit iOS 27.2.1**. Entwicklung mit **Xcode 26.6** (iOS-26-SDK),
  Xcode kann nicht aktualisiert werden.
- **Tests NUR auf Gregs iPhone, nie im Simulator** (Gregs Anweisung vom 8.12.2026: „der Simulator ist
  scheiße“). Alle Unit- und UI-Tests laufen per `xcodebuild test` auf dem iPhone (Befehl unten unter
  „Tests am iPhone“). **Vor jedem Testlauf** prüfen, ob das iPhone verbunden ist
  (`xcrun devicectl list devices`, Zeile „Raphael … connected“). **Ist keine Verbindung möglich, das
  Greg sofort sagen** und nicht auf den Simulator ausweichen. Bauen ohne Tests (`BuildProject`,
  `xcodebuild build`) ist weiter erlaubt.
  - Nur APIs bis iOS 26 verwenden. Keine iOS-27-APIs, keine Beta-Features.
  - Deployment Target bleibt 26.5.
  - Jede Logik muss trotzdem ohne echte Bewegung testbar sein (Unit-Tests + Replay-Modus). Für
    realistische Abläufe die eigenen **Replay-Quellen** (`Infrastructure/Replay`, `*.skireplay`) nutzen.
  - Echte Sensorwerte am iPhone lesen: kleiner, App-gehosteter Test (`@Suite` nur ohne
    `SIMULATOR_DEVICE_NAME`), der die Werte mit `print` ausgibt. Solche Probe-Tests nicht committen.
- **Installation ohne bezahltes Entwicklerkonto**: `Tools/build_ipa.sh` baut ein unsigniertes
  IPA (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`), Greg signiert es unter Windows
  (Sideloadly, kostenlose Apple-ID). Folgen: Signatur hält 7 Tage, Bundle-ID
  `com.greg.Skitracker` nie ändern, App-Erweiterungen nur nach Rückfrage (einzige bisher: `SkitrackerWidgets` für das Tempo
  am Sperrbildschirm, Gregs Wunsch 22.12.2026; die App muss auch ohne sie laufen), keine Berechtigungen außer Info.plist-Einträgen (kein HealthKit, iCloud,
  Push, WeatherKit). Details: `Docs/PLAN.md` Abschnitt 2.1.
- Akku hat Vorrang, Genauigkeit direkt danach.
- **Komplett offline**: Tracking, Karte (Basiskarte, Gelände, Pisten, Lifte) und Pistenplan
  funktionieren ohne Netz (Samnaun = Roaming). Netz ist nur optional für Aktualisierungen.
- Tracking startet **von Hand**; Auto-Start ist eine Option in den Einstellungen (Standard aus).
- Daten **nur lokal** (SwiftData), kein Apple Health, keine Cloud (Ausnahme: Freunde, siehe unten). Export/Backup-Funktion Pflicht.

## Projekt-Fakten

- `Skitracker.xcodeproj` nutzt **ordnersynchronisierte Gruppen**: Jede Datei unter
  `Skitracker/` ist automatisch im App-Target. Keine `project.pbxproj`-Änderungen für neue
  Dateien nötig. Nicht-App-Dateien (Doku, Skripte) gehören **nicht** in `Skitracker/`.
- Build-Settings: Swift 5 Sprachmodus, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`,
  Approachable Concurrency. Alles ist standardmäßig `@MainActor`. Rechenarbeit im
  Hintergrund (Tracking-Engine, Map-Matching, Import) explizit in eigene `actor`s bzw.
  `nonisolated` Funktionen legen.
- Bundle-ID `com.greg.Skitracker`, nur iPhone, nur Hochformat. Persistenz: SwiftData (ab Phase 1).
- Info.plist: generiert aus Build-Settings (`INFOPLIST_KEY_*`, u. a. Berechtigungstexte) plus
  `Config/Info.plist` (Background Mode `location`, Dateifreigabe, Dateityp `.skireplay`).
  `Config/` liegt bewusst außerhalb von `Skitracker/`.
- Tests: Swift Testing (`import Testing`, `@Test`, `#expect`) in `SkitrackerTests/`.

## Architektur in Kürze

```
Features/        SwiftUI-Bildschirme, kennen sich gegenseitig nicht
Services/        @Observable Stores (TrackingService, HistoryStore, ResortStore, SettingsStore)
Core/            UI-freie Logik: Domain, Geo, Sensors (Protokolle), Tracking, Analysis, ResortData
Infrastructure/  Frameworks: LiveSensors, Replay, Persistence (SwiftData), MapRendering (MapLibre), System, Backup
App/             Einstieg, AppEnvironment (Live/Replay/Preview), AppRouter, Tab-Register
DesignSystem/    Farben (Pisten, Speed-Skala), Komponenten, Formatierer
Resources/       Resorts/<id>/ (GeoJSON-Pakete), Replays/, Localizable.xcstrings
```

Harte Regeln:
1. `Core/` importiert **kein** SwiftUI, SwiftData, MapLibre, MapKit oder UIKit. Eigene Typen
   (`GeoPoint`, `TrackSample`, `Segment` …) statt `CLLocation` u. Ä.
2. Sensoren nur über das Protokoll `SensorSource` (liefert `AsyncStream<SensorEvent>`) und den
   `SensorHub`, der alle Quellen zusammenführt. Live: `LiveLocationSource`,
   `LiveAltitudeSource`, `LiveActivitySource`. Replay: `ReplaySensorSource` liefert alle
   Ereignisarten aus einer Datei. Neue Sensorart = neuer Fall in `SensorEvent`.
3. Die `TrackingEngine` läuft unabhängig von der UI. Im Hintergrund keine UI-Updates,
   keine Kartenberechnung, kein Netzwerk (Ausnahme: mit Freunden sendet die App alle 15–60 s die Position).
   **UI-Werte gedrosselt veröffentlichen** (höchstens ~10× pro Sekunde, Muster siehe
   `SensorDebugModel` und `ReplaySensorSource`): Ein `@Observable`-Wert, der sich bei jedem
   Sensorereignis ändert, lässt SwiftUI bei schnellen Replays dauernd neu rendern und die
   Verarbeitung hinkt dann Minuten hinterher.
4. Views schreiben nie direkt in SwiftData, nur über Repositories/Services.
5. Trackpunkte werden als binäre Chunks gespeichert (`TrackChunkRecord`, externalStorage),
   nicht als einzelne SwiftData-Objekte. Schema immer über `VersionedSchema` +
   Migrationsplan ändern.
6. Alle Schwellwerte für Erkennung und Filter gehören in `TrackingTuning`, nicht verstreut
   in den Code.
7. Skigebiets-Daten sind Daten, kein Code: `Resources/Resorts/<id>/manifest.json`,
   `runs.geojson`, `lifts.geojson`, optional `pois.json`, `overrides.json`, `LICENSE.txt`.

## So kommen neue Dinge dazu

| Was | Wie |
|---|---|
| Skigebiet | Ordner unter `Resources/Resorts/` per `Tools/fetch_resort.py` erzeugen |
| Kennzahl | Typ, der `MetricCalculator` erfüllt, in `MetricRegistry` eintragen |
| Sensor | Protokoll-Implementierung (live + replay) im `SensorHub` registrieren |
| Bildschirm | Ordner in `Features/`, Eintrag in `AppTab` bzw. `AppRoute` |
| Kartenebene | Neuer `MapLayer` |
| Kartenanbieter | Neue `MapRenderer`-Implementierung (MapLibre ist Standard) |
| Export | Neuer `TrackExporter` |

## Daten und Lizenzen

- Pisten/Lifte: **OpenStreetMap über OpenSkiMap** (ODbL). Downloads:
  `https://tiles.openskimap.org/geojson/{ski_areas,runs,lifts}.geojson` (täglich aktualisiert).
  Pflicht-Hinweis in der App: „Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap“.
- Karte: **MapLibre Native iOS** (Swift Package, einzige erlaubte externe Abhängigkeit),
  eigener SwiftUI-Wrapper. Offline-Basiskarte als `basemap.pmtiles` (Protomaps/OSM-Ausschnitt),
  Gelände als `terrain.pmtiles` (Mapterhorn), Glyphen/Sprites im App-Paket. Pisten, Lifte und
  Tracks als GeoJSON-Ebenen. Offline-Weltkarte grob (`world.basemap.pmtiles` z0–5, `alps.basemap.pmtiles`
  z6–7). Einzige Ausnahme vom Offline-Prinzip (Gregs Wunsch 8.12.2026): optionale Online-Details außerhalb
  davon (OpenFreeMap, Einstellungen → Karte). Kein Netzabruf für Stile oder Schriften.
- Pisten-Videos (Gregs Wunsch 22.12.2026, zweite Ausnahme vom Offline-Prinzip): YouTube-Player mit Start-/Endzeit aus
  `ischgl.videos.json`, lädt nur nach Antippen, nichts herunterladen. Prüfen: `Tools/check_videos.py`.
- Pistenplan: offizielles Ischgl-Bild, per `Tools/fetch_pistenplan.sh` geladen und eingebaut.
  **Nur private Nutzung**, vor einer Veröffentlichung entfernen.
- Wetter (später): Open-Meteo (CC BY 4.0).
- Zur Laufzeit beim Tracking keine Netzabfragen, außer für die Freunde (Gregs Wunsch 22.12.2026, dritte Ausnahme):
  eigener Server in `../server`, verschlüsselt, nur mit Freunden und eingeschaltetem Teilen. `../docs/features/live-crew.md`.

- Weitere Netzabrufe (Gregs Wunsch 22.12.2026, vierte Ausnahme), alle nur bei offener App, ohne Angaben über den Nutzer und nie für
  das Tracking nötig: offene Lifte/Pisten von ischgl.com und Lawinenstufe (höchstens alle 15 min, wenn eine Ansicht danach fragt,
  `../docs/features/resort-status.md`), Suche nach Updates auf GitHub (höchstens stündlich, beim Öffnen der Einstellungen sofort,
  `../docs/features/app-update.md`).

## Arbeitsablauf für Claude

- **Apple-Skills immer nutzen (Plugin `apple-skills`).** Bei jeder Arbeit an der App vor dem
  Schreiben von Code den passenden Skill per Skill-Tool laden, auch ohne ausdrückliche Aufforderung:
  - Allgemeine iOS-Arbeit, Code-Review, HIG/Barrierefreiheit: `apple-skills:ios`
  - SwiftUI-Views, State, Layout, Listen-Performance: `apple-skills:swiftui`
  - UI-Design, Animationen, Haptik, SF Symbols, Typografie, Liquid Glass: `apple-skills:design`
  - Swift-Sprache, Concurrency, Architektur: `apple-skills:swift`
  - Persistenz mit SwiftData: `apple-skills:swiftdata`
  - Karten, Orte, Geocoding: `apple-skills:mapkit`
  - Langsam, Ruckeln, Speicher, Akkuverbrauch: `apple-skills:performance`
  - Tests und TDD: `apple-skills:testing`
  - App Intents, Foundation Models: `apple-skills:apple-intelligence`
  - Fertige Bausteine (Onboarding, Einstellungen, Widgets, Benachrichtigungen …): `apple-skills:generators`
  - Vor einem Release: `apple-skills:release-review`
  - Bei Aufgaben, die mehrere Bereiche berühren, alle passenden Skills laden. Die Rahmenbedingungen
    oben (nur APIs bis iOS 26, keine externen Abhängigkeiten ohne Rückfrage) haben Vorrang vor den Skills.
- Xcode-MCP (`mcp__xcode__*`): `BuildProject` nach jeder Änderung, `XcodeListNavigatorIssues` für
  Fehler. **Keine** `RunAllTests`/`RunSomeTests`/`RenderPreview` (laufen im Simulator).
- Für UI-Prüfungen den UI-Test **am iPhone** laufen lassen, Screenshots exportieren und ansehen:
  ```bash
  xcodebuild test -project Skitracker.xcodeproj -scheme Skitracker \
    -destination 'id=00008110-000E1C4E2663A01E' -allowProvisioningUpdates \
    -parallel-testing-enabled NO -derivedDataPath build/DDdev \
    -only-testing:SkitrackerUITests -resultBundlePath build/uitest.xcresult
  xcrun xcresulttool export attachments --path build/uitest.xcresult --output-path build/shots
  ```
  Tracking-Abläufe über Einstellungen → Diagnose mit einem Replay prüfen (Tempo bis 300× oder „Sofort“).
- IPA fürs iPhone: `Tools/build_ipa.sh` → `build/Skitracker.ipa` (unsigniert). Das Skript setzt die
  Bundle-ID fest auf `com.greg.Skitracker` und übernimmt Version/Build aus `App/AppVersion.swift`.
- **Versionsnummer bei jedem Commit erhöhen** (Gregs Wunsch vom 7.12.2026): `App/AppVersion.swift`
  (`number`, `build`, `date`, kurze `changes`). Steht unten in den Einstellungen. Seit 31.12.2026 **gemeinsam mit Android
  gezählt**: höchste Nummer **beider** Apps + 1, siehe `../SYNC.md` → „Versionsnummern“.
- **Tests am iPhone** (seit 7.12.2026 möglich, iPhone „Raphael“ per Kabel/WLAN, Xcode mit eigener
  kostenloser Apple-ID): Lokal in `project.pbxproj` Team `FCC3GG62ZX` und Bundle-IDs
  `com.raphaelwinderl.Skitracker{,Tests,UITests}` – diese Änderung **nie committen**.
  `xcodebuild test … -destination 'id=00008110-000E1C4E2663A01E' -allowProvisioningUpdates
  -parallel-testing-enabled NO -derivedDataPath build/DDdev`. UI-Tests beenden und starten die App
  dabei mehrfach (wirkt wie Abstürze). Absturzberichte: `xcrun devicectl device info files --device
  <id> --domain-type systemCrashLogs`. Echte MapLibre-Karte nur so testbar.
- **Signatur auf Gregs iPhone:** seit 24.12.2026 über SideStore direkt am iPhone (zweite Apple-ID, Bundle-ID
  `com.greg.Skitracker.<Team>`), Ablauf in `../docs/features/signature-expiry.md`. Der Mac-Dienst (`Tools/renew_signature.sh`)
  ist auf Gregs Wunsch entfernt und erneuerte nur die per Xcode installierte App; nicht ohne Auftrag wieder einrichten.
- Synthetische Replays: `python3 Tools/make_replay.py` (nur Standardbibliothek, Seed fest).
- Phasenweise vorgehen (siehe `Docs/PLAN.md`, Abschnitt 7). Eine Phase ist fertig, wenn Build
  und Tests grün sind und das Ergebnis am iPhone per Replay geprüft wurde.
- Neue Logik in `Core/` immer mit Tests. Für Erkennungslogik Golden-Tests mit Replay-Fixtures.
- Jede SwiftUI-Ansicht bekommt eine `#Preview` mit `AppEnvironment.preview`.
- Außer MapLibre keine externen Abhängigkeiten (Swift Packages) ohne Rückfrage bei Greg.
- Kleine, thematische Commits. Repo: github.com/Greg945/Skitracker (**öffentlich**, von Greg am 23.12.2026 so bestätigt, auch mit Pistenplan), Branch `main`.
  **Automatisch committen und auf `main` pushen** (Gregs Wunsch vom 6.12.2026): sobald ein
  Feature oder eine Änderung fertig ist und Build + Tests grün sind, ohne nachzufragen. Nie mit
  roten Tests pushen. Danach **automatisch das IPA bauen** (`Tools/build_ipa.sh` →
  `build/Skitracker.ipa`) und Greg den Pfad nennen. **Jeden neuen Build danach veröffentlichen** (Gregs Wunsch vom
  23.12.2026: Der Update-Knopf soll immer das Neueste anbieten): `Tools/publish_release.py` baut das IPA selbst, prüft es und
  legt das GitHub-Release `ios-<build>` an (Regeln in `../docs/features/app-update.md`).
- Annahmen, die nur am echten Gerät prüfbar sind (Akku, Hintergrundverhalten, Sensorrauschen),
  im Code mit `// DEVICE-VERIFY:` markieren und in `Docs/PLAN.md` unter Risiken ergänzen.

## Aktueller Stand

- 5.12.2026: Projekt aus der Xcode-Vorlage (SwiftUI + SwiftData, `Item`-Beispiel noch drin).
  Plan und Architektur festgelegt und an Gregs Antworten angepasst (Entscheidungen in
  `Docs/PLAN.md` Abschnitt 11).
- 5.12.2026: **Phase 0 fertig.** Ordnerstruktur, Tab-Gerüst (Platzhalter), Info.plist mit
  Hintergrund-Standort, Domain-/Geo-Typen, Sensor-Schnittstellen mit Live- und Replay-Quellen,
  Diagnose-Bildschirm (Einstellungen → Sensoren & Replay), synthetischer Skitag (6 Abfahrten,
  6 Liftfahrten, ~2 h), 16 Unit-Tests + 2 UI-Tests grün, unsigniertes IPA baut (arm64, ~250 KB).
  Die Geometrie des synthetischen Tages ist noch eine grobe Näherung; echte Pisten ab Phase 3.
  Bekannt: Rohdistanz ist durch GPS-Rauschen in Pausen zu hoch → Filter in Phase 1.
- 5.12.2026: **Phase 1 fertig (Tracking MVP).** `TrackingEngine` mit Filtern (Ausreißer,
  Genauigkeit, Sprünge), Baro/GPS-Höhenfusion, Höhen-Hysterese, Höchstgeschw. nur bei 3 Messungen
  in Folge, Distanz per Doppler-Integration. Speicherung in SwiftData (Schema V1, Trackpunkte als
  Binärblöcke), Wiederaufnahme nach App-Neustart, Backup-Export/-Import (JSON), Tabs Heute
  (Start/Stopp, Live-Werte) und Verlauf (Liste + Tagesdetail), Testmodus-Replay in den
  Einstellungen. Goldener Test: Distanz/Höhe/Max im Toleranzbereich. 30 Unit-Tests + 4 UI-Tests
  grün, IPA ~370 KB.
  Lehre: `DayRepository` muss den `ModelContainer` festhalten (sonst Absturz in SwiftData).
  UI-Tests: `-uiTesting YES` (Speicher im RAM), `-trackingReplay <datei>`, `-trackingReplaySpeed <n>` (0 = sofort).
- 5.12.2026: **Phase 2 fertig (Abfahrten/Liftfahrten).** `SegmentDetector` (rein, deterministisch,
  `SegmentTuning`): Rohart je Punkt aus Tempo und Steigrate, dann Nachbearbeitung (Kleinstabschnitte,
  Stopps/Ziehwege < 2 min überbrücken, Phantom-Abfahrten und Mini-Lifte umdeuten, Pause vor Lift =
  Anstehen, außer > 20 min). Abschnitte liegen als JSON-Cache am Tag (Schema V2, leichte Migration
  von V1) und werden bei neuer `SegmentDetector.version` aus den Punkten neu berechnet; Backups
  enthalten sie nicht. Live-Zähler und „Im Lift / Auf der Piste“ auf Heute, Tagesablauf-Band,
  Abfahrts- und Liftlisten mit Detail im Verlauf. Zweites Replay `ischgl_hard_day` (Stopp, langer
  Ziehweg, Schlepplift, Funkloch, Ausreißer, Rutscher beim Gehen). Erkennung trifft beide Tage exakt
  (5/6 und 4/5), Grenzen < 30 s. 44 Unit-Tests + 5 UI-Tests grün.
  Hinweis: Replay-Sollwerte fassen gleiche Abschnitte hintereinander zusammen (eine Abfahrt Gipfel → Tal).
  Tests mit eigenem `-derivedDataPath build/DD`, falls Xcode gleichzeitig offen ist.
- 5.12.2026: **Phase 3 fertig (Ischgl-Daten und Karte).** Datenpaket Ischgl per
  `Tools/fetch_resort.py` (OpenSkiMap-GeoJSON: 526 Pisten, 47 Lifte; Protomaps-Basiskarte z0–15 und
  Mapterhorn-Gelände z0–12 als PMTiles, ausgeschnitten mit eigenem `Tools/pmtiles_extract.py`,
  da fremde Binaries nicht ausgeführt werden dürfen). MapLibre Native 7.1 (SPM) mit lokalem Stil
  (`MapStyle`, nur `pmtiles://file://` und `file://`-Glyphen). Pistenplan Silvretta Arena als
  zoombares Bild (`Tools/fetch_pistenplan.sh`, nur private Nutzung). `MapMatcher` (HMM/Viterbi,
  `SpatialIndex`) ordnet Abfahrten Pisten und Liftfahrten Liften zu, Schlüssel = `groupKey`
  (`piste:<ref>`, `lift:<ref>`; Sektionen wie Silvrettabahn I/II teilen den Schlüssel).
  `DayAnalyzer` (Version 2) = Erkennung + Zuordnung; Cache wird bei neuer Version neu berechnet.
  Verlauf/Statistik zeigen Pisten und Lifte mit Anzahl, Karte mit Track und Detailblättern.
  Drittes Replay `ischgl_real_day` fährt die echten Pisten (Dijkstra durchs Pistennetz).
  53 Unit-Tests + 8 UI-Tests grün, IPA ~18 MB.
  Lehren: Dieser Mac ist eine VM ohne Metal → MapLibre stürzt im Simulator ab; `MetalSupport`
  schaltet dort auf die vereinfachte `SchematicMapView` um. Die echte Karte nur am iPhone prüfbar.
  Ressourcen landen flach im Bundle → eindeutige Namen (`ischgl.runs.geojson`, `glyph~Font~0-255.pbf`).
- 5.12.2026: **Phase 4 fertig (Heatmap und Analyse).** `Core/Analysis`: `SpeedScale` (feste Skala
  0–80 km/h, Hex-Farben für Karte und SwiftUI), `SpeedHeatmap` (Stücke ähnlicher Geschwindigkeit,
  schnellster Punkt über 3 Punkte gehalten), `ElevationProfile` (nach Strecke ausgedünnt),
  `RecordBook` (Rekorde, Bestwerte je Piste aus `ElementMatch.duration/maxSpeed`),
  `PisteCollection` (nummerierte Pisten je Farbe, Abzeichen; Teilgebiete wie Samnaun über
  `regions` im resort.json, erkannt am Buchstaben der Liftnummer). `DayAnalyzer.version` = 3.
  Abfahrtsdetail: Heatmap-Karte (feste Vorschau, „Große Karte“ zum Zoomen), Legende, schnellster
  Punkt, Höhenprofil (Swift Charts, Tippen markiert die Stelle auf der Karte). Tagesdetail:
  Höhenverlauf. Statistik: Rekorde (führen zum Tag) und Pisten-Sammlung. 54 Unit-Tests + UI-Tests grün.
  Lehre: Karten in Listen ohne Gesten (`interactive: false`), sonst schluckt die Karte das Scrollen;
  `GeometryReader` in Listen hat beim ersten Erscheinen oft Größe 0 → erst bei echter Größe einpassen.
- 6.12.2026: **Phase 5 fertig (Akku und Automatik).** `Core/Power/PowerPolicy`: Zustände
  Bewegung/Lift/Stillstand live aus Tempo, Barometer-Steigrate und Bewegungs-Coprozessor; je Profil
  (Akku-Sparer, Ausgewogen, Präzise, Benutzerdefiniert) eine `LocationConfiguration`. Raus aus dem
  Lift nach 8 s ohne Steigen, Auto-Pause nach 2 min Stillstand, Aufwachen per Tempo, Höhenänderung
  ≥ 4 m oder Aktivität. `TrackingService` setzt die Raten an allen `LocationConfigurable`-Quellen
  (Replay protokolliert sie nur). Auto-Start per `CLMonitor` um das Skigebiet (Mitteilung oder
  direkt, Standard aus, „Immer“ wird erst beim Einschalten gefragt), Auto-Stopp (`AutoStopRule`:
  20 min außerhalb oder ab 15 Uhr 45 min Ruhe). Akkuverbrauch je Profil gemessen (`BatteryMeter`,
  Einstellungen). Start/Wiederaufnahme schon in `SkitrackerApp.init` (Hintergrund-Neustart).
  Damit die Erkennung auch mit gedrosseltem GPS stimmt: `TrackingEngine` setzt Stand-Punkte, wenn
  GPS 20 s schweigt und das Barometer ruhig ist; `SegmentDetector` (Version 2) nimmt für die
  Steigrate mindestens die Nachbarpunkte, misst Kleinstabschnitte bis zum nächsten Abschnitt und
  überbrückt Unterbrechungen aus mehreren Teilen. `DayAnalyzer.version` = 4. Test bildet den
  `distanceFilter` nach: alle drei Replays ergeben mit Akku-Sparer dieselben Zahlen.
  63 Unit-Tests + 7 UI-Tests grün. DEVICE-VERIFY: echter Verbrauch, Region-Ereignisse, direkter
  Start aus dem Hintergrund.
- 6.12.2026: **Phase 6 fertig (Komfort).** GPX-Export auf Gregs Wunsch weggelassen.
  Teilen-Bild (`Features/Share`: `ShareCard` 360×450 per `ImageRenderer` ×3, Track ohne Karte nach
  Tempo eingefärbt, `ShareLink`; Knopf „Teilen“ im Tagesdetail). Tag abspielen
  (`Features/Replay/DayReplayView`, `Core/Analysis/DayTimeline`): Marker auf der Karte, Uhrzeit,
  Tempo, Höhe, Piste/Lift, Schieberegler, 60–900× Zeitraffer. App Intents ohne Erweiterung
  (`App/Intents`: Skitag starten/beenden/Stand, deutsche Siri-Phrasen). Signatur-Ablauf
  (`ProvisioningProfile` schneidet die Plist aus `embedded.mobileprovision`, `SignatureService`):
  Banner auf Heute ab 2 Tagen vorher, Mitteilung am Vortag 18 Uhr, Datum in Einstellungen → Info.
  UI-Test-Argument `-signatureDaysLeft <n>` täuscht ein Profil vor. 68 Unit-Tests + 8 UI-Tests grün.
  DEVICE-VERIFY: Sideloadly legt das Profil ins Paket, Siri-Phrasen auf Deutsch.
- 6.12.2026: **Phase 7 fertig (Erweiterungen).** Weitere Skigebiete auf Gregs Wunsch vorerst nicht,
  nur Ischgl. `Core/Analysis/WaitTimes`: Wartezeiten aus eigenen Daten (`.queue` vor einer Liftfahrt,
  sonst 0), je Lift und Uhrzeit, Ansicht unter Statistik → Wartezeiten (keine öffentlichen
  Live-Daten für Ischgl). `Core/Analysis/TurnAnalysis`: Schwünge aus dem GPS (alle 4 m abgetastet,
  Falllinie über 80 m geglättet, Seitenwechsel mit 2 m Hysterese), Stil, Rhythmus, Spurbreite im
  Abfahrtsdetail; nur Schätzung bei 1 Hz. `Core/Safety/FallDetector`: ≥ 30 km/h → < 1 m/s in 3 s,
  dann 45 s innerhalb 15 m, nicht an einer Talstation (120 m) → Blatt „Alles in Ordnung?“ mit
  112/140/1414 und Standort teilen, Mitteilung im Hintergrund; Schalter „Sturz-Hinweis“ (Standard an,
  `AutomationSettings` dekodiert alte Daten tolerant). Kein Fehlalarm in den drei Replays.
  Wetter: Open-Meteo (ohne Schlüssel) für tiefste Talstation und höchste Bergstation, 3 Tage,
  stündlich neu, Cache in Caches/weather.json, Karte auf Heute. UI-Test-Argumente `-weatherSample`,
  `-simulateFall`. 82 Unit-Tests + 9 UI-Tests grün. Widgets/Live-Aktivität nicht gebaut
  (bräuchten eine App-Erweiterung, mit kostenloser Signatur unsicher).
  DEVICE-VERIFY: Sturz-Hinweis im echten Gelände (Fehlalarme?), Technik-Werte mit echtem GPS.
  Nächster Schritt: offen, Greg fragen (Gerätetest am Berg, Feinschliff).

- 6.12.2026: **Redesign „Neon Glacier“** (am 9.12. durch „Pulverschnee“ ersetzt, Lehren gelten weiter). App immer im Dunkelmodus (`RootView`), Nachthimmel-Hintergrund
  mit Polarlicht-Schimmer und Bergsilhouette, Eis-Cyan → Violett als Hauptverlauf, Orange → Pink für
  Lifte, Gold für Rekorde. Alles über `DesignSystem/Theme.swift` (Farben, `Spacing`, `Radius`,
  `AppTextStyle` + `.appText`) und `DesignSystem/Components.swift` (`AppBackground`, `.appScreen()`,
  `.card()`, `.gradientCard()`, `.themedRow()`/`.bareRow()` für Listen, `IconBadge`, `SectionTitle`,
  `PisteDot`, `ProgressRing`, `HeroStatPill`, `GlowButtonStyle`, `GhostButtonStyle`, `Banner`).
  Heute: Tacho (`SpeedGauge`) mit Live-Punkt, Leuchtknopf, Kacheln. Verlauf: Datums-Kacheln, Hero-Karte
  im Tagesdetail (`DayHeroCard`). Statistik: Saison-Hero, Rekorde in Gold.
  Regeln: keine festen Farben/Größen in Views, nur Tokens. Listen: Inhalt in `Group { … }.themedRow()`,
  Liste mit `.appScreen()`. Schwarze Pisten immer mit `PisteDot` (heller Rand), sonst unsichtbar.
  Lehren: `strokeBorder(LinearGradient)` in einer langen generischen Modifier-Kette stürzte im
  Simulator ab (`swift_retain` in `StrokeBorderShapeView`) → Karte als eigener `CardModifier`.
  Keine großen `blur`/`.shadow` auf zusammengesetzten Views und kein Material im Hintergrund:
  blockiert den Software-Renderer der VM (UI-Tests verlieren Taps) und kostet Akku; Leuchten als
  `RadialGradient` bzw. eigene Ebene dahinter. Verlaufsflächen wirken im Simulator blasser als
  erwartet (Ringe/Tacho stimmen) → Farben am iPhone prüfen. 82 Unit-Tests + 9 UI-Tests grün.
- 6.12.2026: **Pisten und Lifte auf der Karte antippen → Detailblatt mit Statistik.**
  `Core/Analysis/ElementStats.swift`: deine Fahrten je `groupKey` über alle Tage (Anzahl, Tage,
  Bestzeit, Ø-Zeit, Höchsttempo, bestes Ø-Tempo, Strecke; Lifte: Ø/längste Wartezeit, Ø Fahrzeit,
  Höhenmeter). Bestzeit/Ø zählen nur Fahrten ab der halben üblichen Strecke (kein Fantasie-Rekord
  aus gestreiften Stücken). `Core/Domain/ElementFacts.swift`: Daten der ganzen Piste/Bahn über alle
  OSM-Wege (Länge ohne Pistenflächen, Start/Ziel, Gefälle, geschätzte Fahrzeit bei 25 km/h; Lifte:
  Fahrzeit laut Plan, Tempo, Kapazität). `ElementDetailSheet` zeigt Hero mit „Schon gefahren“ /
  „Noch nicht gefahren“, „Die Piste“/„Der Lift“, „Deine Zeiten“ und „Deine Fahrten“ (führen zum Tag).
  UI-Test-Argument `-mapSelect <groupKey>` öffnet das Blatt direkt (Simulator kann MapLibre nicht
  antippen). 88 Unit-Tests + 10 UI-Tests.
- 7.12.2026: **Fix: Antippen auf der echten Karte ging am iPhone nicht.** Der eigene Tipp-Erkenner
  wurde vom eingebauten Einfach-Tipp von `MLNMapView` blockiert (am iPhone bestätigt, 7.12.). Jetzt: Erkenner mit Delegate
  (`shouldRecognizeSimultaneouslyWith` = true), wartet nur auf Doppeltipp und Tippen-und-Ziehen.
  Treffer kommt nicht mehr aus `visibleFeatures`, sondern aus `Core/Matching/ElementPicker`
  (Abstand zu Pisten-/Liftlinien, Radius 22 pt in Metern, Lift gewinnt bei ähnlichem Abstand);
  die vereinfachte Karte nutzt dieselbe Logik. `MapSelection` liegt jetzt in Core. 91 Unit-Tests + 10 UI-Tests.
- 7.12.2026: **Sensoren live und Gruppen statt langer Listen.** `Core/Sensors/SensorSnapshot`: letzte
  Rohwerte aller Sensoren mit Zählern, gleitender Rate, Alter und Barometer-Steigrate; `TrackingService.sensors`
  (gedrosselt) und `SensorDebugModel.stats.sensors`. Einstellungen → Entwickler → **Sensoren live**
  (`SensorInspectorView`): GPS (Position, Tempo, Qualität), Barometer, Bewegungs-Coprozessor, bei laufender
  Aufzeichnung Auswertung und Akku-Steuerung, dazu Gerät/Berechtigungen; ohne Aufzeichnung misst die Ansicht
  selbst. Einstellungen gruppiert mit Unterseiten (Akku & GPS, Automatik, Testmodus, Replay-Diagnose).
  Neue Bausteine `StatCell`/`StatGrid`/`StatGroup`/`GroupPicker` (`DesignSystem/StatGrid.swift`): Technik
  (Stil, Schwünge, Linie), Tages- und Abfahrtsdetail (Kennzahlen als Gruppen, Abfahrten/Liftfahrten/Pisten/
  Lifte per Umschalter), Pisten-/Lift-Blatt. Regel: zusammengehörige Werte als `StatGroup`, nicht als lange
  `LabeledContent`-Liste. Tests nur seriell (VM lahmt sonst); seit 8.12. nur noch am iPhone.
- 7.12.2026: **Version 1.1 (Build 2): Fahrten während der Aufnahme, bewegliche Karten.** „Heute“ zeigt
  während der Aufnahme die Karte „Bisherige Fahrten“ → `LiveDayView`: `TrackingService.analyzeLiveDay()`
  wertet die Punkte im Speicher auf Abruf aus (DayAnalyzer, abseits des Main Actors, speichert nichts),
  Anzeige wie im Verlauf über `DayRunsSection` und `SegmentDetailView`/`RunAnalysisSection`/`DayMapView`
  mit `TrackData` (Core) statt Speicher. Alle Karten sind verschieb- und zoombar, auch die Heatmap in der
  Liste (Gregs Wunsch; Liste scrollt außerhalb der Karte). Versionsanzeige unten in den Einstellungen.
  Absturz-Analyse am iPhone: einziger Bericht vom 6.12. 20:31 (`setLineDashPattern`, in `47a637e`
  behoben); „Abstürze“ am 7.12. waren die UI-Tests, die die App neu starten.
- 8.12.2026: **Version 1.2 (Build 3): Sensoren überarbeitet, Sensor-Labor.** Am iPhone gemessen (Gerätetest per
  `xcodebuild test` mit App-gehostetem Test): `CMMotionActivity.startDate` lag Sekunden bis Stunden zurück und
  verfälschte Startzeit/Laufzeit → `ActivityReading.timestamp` = Eingang, `since` = Beginn. Erster GPS-Punkt war
  55 s alt (Cache) → `LiveLocationSource` verwirft bis zum ersten frischen Punkt alles älter als
  `TrackingTuning.maxLocationAgeAtStart`. Neu: `SensorEvent.absoluteAltitude` (`CMAltimeter` absolute Höhe,
  ±10 m; Zeitstempel kommt dort in Sekunden seit 2001, siehe `Date(coreMotion:)`) korrigiert in `AltitudeFusion`
  den Barometer-Versatz statt der GPS-Höhe. `SensorEvent.motion` (`LiveMotionSource`, 25 Hz → 1 Hz verdichtet:
  Stoß, Vibration, Drehrate) nur im Profil „Präzise“; `FallDetector` verlangt dann einen Stoß ≥ 1,5 g.
  „Präzise“ nutzt `kCLLocationAccuracyBestForNavigation` (`Accuracy.navigation`). `TrackingTuning` dekodiert
  tolerant (neue Felder in gespeicherten Engine-Zuständen). Rohdaten echter Aufzeichnungen landen als
  `.skireplay` in Dokumente/Replays (`RawSensorRecorder`/`ReplayEncoder`, Schalter im Testmodus, Standard an).
  **Sensor-Labor** (Einstellungen → Entwickler, `Features/SensorLab`, wie phyphox): 10 Sensoren mit Live-Kurven
  (`SensorSeries` dünnt min/max-erhaltend aus, `SensorLabModel` veröffentlicht 10×/s), CSV-Export nach Pause,
  Experimente Hangneigung (`Inclinometer`) und Höhen-Vergleich; im Simulator künstliche Werte
  (`LabSensorReader`). UI-Test `testSensorLab`.

- 8.12.2026: **Version 1.3 (Build 4): Technik-Analyse, Weltkarte, Standort im Pistenplan, Testmodus Gehen.**
  `Core/Sensors/MotionFeatures` (`MotionFeatureExtractor`, 25 Hz → 1 Hz): Drehrate um die Senkrechte (lageunabhängig
  aus Gyroskop · Schwerkraft), Links/Rechts-Wechsel, G-Kraft, Flugzeit (freier Fall < 0,35 g). Werte landen über die
  Engine in `TrackPoint.motion` (Codec v2, 52 Byte; v1 bleibt ohne Bewegungsdaten). `Core/Analysis/MotionTechnique`:
  Aufkantwinkel tan φ = v·ω/g, Kurven, Carving-Anteil, Sprünge → Abfahrtsdetail. Schalter „Technik-Analyse“
  (`PowerSettings.motionAnalysis`, tolerant dekodiert); `LiveMotionSource` pausiert außerhalb von Abfahrten
  (`MotionPausable`). Karte: Standort mit Blickrichtung (MapLibre-Puck), Knopf aus/folgen/drehen, Weltzoom, Stil mit
  Quellen world/alps/online/basemap (`MapStyle`). Pistenplan: `PlanProjection` (Thin-Plate-Spline, Passpunkte
  `ischgl.pistenplan.json`) + `LiveCompass`. `TrackingMode` (ski/walkingTest) mit eigenen Schwellwerten, am Tag
  gespeichert (Schema V3, leichte Migration), Gehen-Tage nicht in Statistik. UI-Test-Argumente `-planLocation
  lat,lon,heading`, `-mapZoom <n>`. 132 Unit-Tests + 12 UI-Tests am iPhone grün.
  Lehre: Gesten auf `MLNMapView` gehen im UI-Test nicht (kein Element) → Zustand per Startargument setzen.
- 8.12.2026: **Version 1.4 (Build 6): Technik-Schalter, Sprünge auf der Karte, Tage löschen.** Schalter
  „Technik-Analyse“ als eigener Abschnitt auf der Einstellungen-Startseite (`MotionAnalysisSection`; Schalterzeilen
  mit `SettingsToggleLabel`, `SettingsRow` bricht in `Toggle` um). `MapTrack.Parts.jumps` → violette Punkte
  „Sprung x s“ auf der Heatmap (MapLibre und vereinfachte Karte). Verlauf: Wischen, Kontextmenü, „Bearbeiten“ und
  Menü im Tagesdetail löschen mit Rückfrage (Detail: erst zurück, dann löschen). Replay `ischgl_technique_demo`
  (`Tools/add_motion_demo.py`). 134 Unit-Tests + 14 UI-Tests am iPhone grün.
- 8.12.2026: **Version 1.5 (Build 7): Technik live auf Heute.** `Core/Analysis/LiveTechnique` (fortgeschrieben je
  Punkt, „aktuell“ nach Sensorzeit, nach Neustart aus den Punkten neu aufgebaut), `TrackingService.technique`
  (gedrosselt), `LiveTechniqueCard` (Neigungszeiger, G-Kraft, Tageswerte, Sprung-Abzeichen + Haptik), nur wenn
  Bewegungssensoren aktiv sind oder Daten vorliegen. UI-Test `testLiveTechniqueOnToday` (Demo-Replay 40×).
  138 Unit-Tests + 15 UI-Tests am iPhone grün. Lehre: Container-`accessibilityIdentifier` überdeckt die IDs der
  Kinder → vorher `.accessibilityElement(children: .contain)`.

- 9.12.2026: **Version 2.0 (Build 8): Redesign „Pulverschnee“ (helles Thema, 3 Tabs).** Nach Gregs Vorlage
  (helle Ski-App mit gezeichneter Berglandschaft). App immer hell (`RootView`). Tokens in `DesignSystem/Theme.swift`
  (Himmel/Schnee/Lavendel für die Landschaft, Tinte `#1F2347` für Text, Akzent Violett, Rosa → Violett nur auf dem
  Hauptknopf, Pisten blau, Lifte rosa). Neue Bausteine: `AlpineScene` (gezeichnete Landschaft in einem `Canvas`,
  statisch), `DayRelief` (Tag als Sägezahn-Silhouette, Lift hoch rosa, Piste runter blau; Erkennungszeichen der App),
  `SpeedReadout`, `FigureLabel`, `FrostChip`, `.card()` (milchige Tafel), `.insetPanel()` (weiße Innenfläche),
  `PrimaryButtonStyle`/`SecondaryButtonStyle`/`RoundIconButtonStyle`, `SwipeStartButton`. Keine Versalien, keine
  Leuchteffekte, Gewichte bis Semibold. Tabs: **Heute** (`TodayView`: Karte bildschirmfüllend, Live-Tafel mit „Mehr“
  für alle Werte, Technik, bisherige Fahrten), **Berg** (`Features/Mountain`: Landschaft mit Wetter, Pistenplan,
  Pisten-Sammlung, Wartezeiten, deine Pisten/Lifte), **Saison** (`Features/Season`: Saison-Gebirge aus den
  Tagesreliefs, Umschalter Skitage | Rekorde als Lifttickets; `SeasonTotals` rechnet für Berg und Saison).
  Einstellungen als Blatt über `SettingsButton` (Zahnrad, `open.settings`, „Fertig“ = `settings.done`).
  `MapScreen` und `StatsView` entfallen, `HistoryView.swift` heißt jetzt `DayDetailView.swift`. Teilen-Bild ebenfalls hell.
  UI-Test-Hilfen `openSettings`/`closeSettings`/`firstDay`; `-mapSelect` öffnet das Blatt erst, wenn ein Tag gespeichert ist.

- 18.12.2026: **Build 9: Repo-Umbau für iOS + Android.** Die iOS-App liegt jetzt komplett in `ios/` (Xcode-Projekt,
  Quellen, Tests, `Tools/`, `Docs/PLAN.md`); alle Pfade im Projekt sind relativ, an der App ändert sich nichts.
  Neben `ios/` gibt es `android/` (Kotlin/Compose), `docs/features/` (Beschreibung jeder Funktion für beide
  Plattformen) und `SYNC.md`. Ab jetzt: Commit-Präfix `[ios]`, und bei neuen oder geänderten Funktionen im selben
  Commit die Datei in `../docs/features/` anlegen/anpassen (Regeln in `../CLAUDE.md`).
  Lokale Klone auf dem Mac: vor `git pull` lokale Änderungen (Team/Bundle-IDs in `project.pbxproj`) mit
  `git stash` sichern, danach `git stash pop`; Xcode-Projekt dann unter `ios/Skitracker.xcodeproj` öffnen.

- 17.12.2026: **Versionen 2.1–2.6 (Build 10–15): Sensorfusion nach `Docs/FUSION_PLAN.md`** (Abweichungen dort in
  Abschnitt 10, Gerätecheckliste in Abschnitt 11). Profile sind Vorlagen für einen `SensorPlan` (Core/Power): Akku-Sparer,
  Ausgewogen (Standard), **Technik** (50 Hz, Rohdaten, Fusion), **Maximal** (Rohwert `precise`, 100 Hz, Navigations-GPS,
  auch im Lift), Benutzerdefiniert mit allen Einzelwerten; „Maximal für heute“ (`PowerSettings.maximumForDay`) auf Heute
  und in den Einstellungen; „Automatisch sparen“ bei wenig Akku/Stromsparmodus. `LiveMotionSource` liefert mit 25/50/100 Hz
  `SensorEvent.imu(ImuBatch)` (1 Paket/s, Zeitanker Datum + Laufzeit); `RawSensorRecorder` schreibt sie binär in
  `<Rohdatei>.skimotion` (`ImuFileCodec`, 44 Byte/Messung). Live-Kurvenlage zeitgleich aus Drehrate und interpoliertem
  Doppler-Tempo, Radius dazu (`PointMotion.lean/radius`, `TrackPointCodec` v3). `Core/Fusion`: ESKF mit 16 Zuständen,
  Yaw-Suche, χ²-Gating mit Notausgang, ZUPT/ZARU, Barometer-Bias, RTS-Glättung, Ausgabe 25 Hz (`FusedRun`), Variante
  „Apple-Lage“ als Standard. `FusionService` rechnet nach jeder Abfahrt/am Tagesende/beim Laden/von Hand, Ergebnis in
  `FusedRunRecord` (Schema V4), im Backup, Export CSV/GPX (`TrackExporter`). `TurnSegmentation`: Schwünge aus der
  Krümmung der fusionierten Bahn (nicht der Rumpf-Drehrate), Karte nach Tempo oder Kurvenlage, Hangneigung aus
  `TerrainTiles` (eigener PMTiles-Leser, ± 1 m). Demo `ischgl_fusion_demo` (Tools/imu_sim.py, mit Wahrheit) →
  fusioniert 2,1 m RMS, 52/52 Schwünge. Python-Referenz in `Tools/reference_pipeline` (nur zum Lesen).
  UI-Test-Argument `-powerProfile <rawValue>`. Reine Rechenlogik lässt sich auf dem Mac mit `swiftc` und einem kleinen
  `main.swift` gegen `Skitracker/Core` vorab prüfen (kein Simulator); Tests trotzdem nur am iPhone.
- 19.12.2026: **Version 2.7 (Build 17): Nacharbeit nach Review der Fusion** (Entscheidungen in `Docs/FUSION_PLAN.md`
  Abschnitt 10 „Nacharbeit“). Filter startet in Fahrt aus dem GPS (Stillstand nur mit GPS-Bestätigung am Anfang),
  Notausgang auch für die GPS-Geschwindigkeit, `FusedRun.algorithmVersion` 2. Sensoren im Lift starten, sobald es
  3 s nicht mehr steigt (`PowerPolicy.liftEnding`). Live-Kurvenlage × Verhältnis Bahn/iPhone-Drehrate aus den
  fusionierten Abfahrten des Tages (`TrackingEngine.addBodyTurnRatio`). IMU-Querkraft je Messung (`FusedRunCodec` v2)
  als Gegenprobe, Kurvenlage gegen Hangneigung, Schwunggrenzen nach einem Halt. `imu_sim.py` mit Kippfehler der
  Apple-Lage und neuem Replay `ischgl_fusion_lift`. Entwickler → „Fusion A/B“. Mac-Prüfstand jetzt unter
  `build/harness` (in `ios/`, nicht im Repo).
- 20.12.2026: **Build 18: erster Spaziergang ausgewertet** (`Docs/FUSION_PLAN.md` Abschnitt 10 „Erster Spaziergang“).
  Kurze Teilstücke beim Umstecken werden dem Nachbarn zugeschlagen statt ausgelassen (vorher fehlten die ersten 19 s).
  Daten vom iPhone ohne Export holen: `xcrun devicectl device copy from --device <id> --domain-type appDataContainer
  --domain-identifier <Bundle-ID> --source Documents/Replays --destination …` (geht für die per Xcode installierte App);
  SwiftData lagert große Bahnen nach `Library/Application Support/.Skitracker_SUPPORT/_EXTERNAL_DATA` aus.

- 20.12.2026: **Version 3.0 (Build 19): Redesign „Kobalt & Violett“ und Funktionen nach Nieve** (Gregs Auswahl aus
  dem Vergleich mit der App Nieve: Pisten-Prozent, Freunde, Navigation, Rekordkarten, Fahrten-Balken, große Zahlen,
  Mini-Grafiken, Tagesdetail mit Karte und Blatt, Sprung-Punkte). Tokens in `Theme.swift`: zwei Hauptfarben Kobalt
  `#3A5BF0` (Auswahl, Knöpfe) und Violett `#7B4DFF` (Abfahrten, zweite Tafelfarbe), Kontrast Mint `marker` `#3EE0A8`
  (nur Füllung mit Tinte darauf, Schrift `markerInk`), Papier `#F7F6FF`, Tinte Navy `#14182E`; `Theme.fills`/`onFill`
  für abwechselnde Tafeln, auf Kobalt/Violett weiße Schrift (`onAccent`). Kein Orange/Gelb (Gregs Wunsch). Skizzen in
  `DesignSystem/Doodles.swift` (`Doodle`, `MarkerStroke`, `DoodleEmptyState`), Doodle je Unterseite im `TabHeader`
  (`AppRouter.*Page.doodle`). Verworfen: dunkles Glas-Design und Tangerine/Gelb. Sticker-Stil (`StickerShape`,
  `CapsuleSticker`: Tinte-Rand + harter Versatz-Schatten ohne Blur), neue Bausteine in `DesignSystem/Bold.swift` und
  `DayCharts.swift`. Vier Tabs (`AppTab`: Heute, Berg, Verlauf, Profil) mit Unter-Tabs (`TabHeader`/`SegmentTabs`),
  Auswahl in `AppRouter` (in `AppEnvironment.router`). `Core/Routing/SkiRouter.swift` (Pistengraph bergab aus den
  Höhen in `runs.geojson`, Lifte Tal → Berg, Dijkstra, Schritte), `NavigationService`, `Core/Crew` (`CrewCard`
  `.skicrew`, `HeadToHead`, `DemoFriend` „Alex“ fährt eine Runde über echte Pisten), `CrewStore`, Karten-Ebenen für
  Route und Freunde (`MapOverlays`), Freunde auf dem Pistenplan. `Features/Season` heißt `Features/HistoryTab`
  (`HistoryView`). Einstellungen zusätzlich im Profil (`SettingsView(embedded: true)`).
  Lehren: Container-`accessibilityIdentifier` ohne `.accessibilityElement(children: .contain)` versteckt die IDs der
  Kinder (Knopf „navigate.start“ war im UI-Test nicht zu finden). Im Tagesdetail im Blatt scrollen
  (`detail.panel`), nicht auf der Karte. Unter-Tab-Knöpfe haben das Etikett ihres Titels (z. B. `app.buttons["Freunde"]`)
  und die ID `<bereich>.tabs.<index>`.

- 20.12.2026: **Version 3.1 (Build 21): Höhe mit Barometer-Prüfung (KORREKTUR2).** `Core/Tracking/VerticalEstimator`
  ersetzt `AltitudeFusion`: GPS-Kalman für die Höhe, laufende Prüfung k (Barometer/GPS) nur in Bewegung. Reagiert das
  Barometer nicht, kommt die Höhe aus dem GPS; die Wechsel sind ohne Sprung. Apples absolute Höhe ist nur noch ein
  Startwert. Hysterese 2 m bzw. 4 m. PowerPolicy mit eigenem Schätzer und längeren Fenstern im GPS-Modus.
  `VerticalReanalysis` prüft den Tag nachträglich (beim Laden in `DayRepository.points(of:)`; `storedPoints(of:)`
  liefert die Rohpunkte, z. B. fürs Backup). `DayAnalyzer.version` 5, Trackpunkte v4/v5 mit Quelle und roher
  GPS-Höhe (`../docs/formats.md`). Fusion: Barometer nur, wo plausibel; Teilstücke übernehmen Höhe und Bias;
  Geländemodell auf der Abfahrt (`FusionService.terrainFor`); `FusedRun.algorithmVersion` 4. Verhalten:
  `../docs/features/altitude.md`, Abweichungen und Zahlen in `Docs/FUSION_PLAN.md` Abschnitt 10, Gerätetests in
  Abschnitt 11 (Treppentest). Mac-Prüfstände für Höhe liegen nur im Scratchpad. Gregs Spaziergang kommt nie ins
  Repo, Tests sind synthetisch. Build 22 (22.12.): im GPS-Modus zählt im Stand nichts (`VerticalEstimator.isMoving`),
  Moduswechsel schließt an die Höhe vor dem auslösenden Fix an. Build 23 (22.12.): fusionierte Bahn in festem
  40-ms-Raster (`FusionEngine.resample`, `FusedRun.algorithmVersion` 5). Build 24 (22.12.): Glättungsverlust in
  `TurnSegmentation` zurückgerechnet; Barometer-Urteil gemerkt (`VerticalTuning.barometerSuspect`), denn Gregs
  Barometer steht auf 100,75 kPa fest (Sensor am iPhone reagiert nicht).

- 22.12.2026: **Version 3.2 (Build 25): Pisten-Videos.** `PisteVideo`/`PisteVideoCatalog` (Core), `YouTubeClipPlayer`
  (`Infrastructure/Video`, WKWebView + IFrame-API), `PisteVideoCard` im `ElementDetailSheet`. Verhalten und Auswahlregeln:
  `../docs/features/piste-videos.md`. Lehren: Fehler 153 vermeidet `loadHTMLString` mit `baseURL https://<bundle-id>`;
  YouTube sperrt automatische Abrufe der Videoseiten nach einigen Hundert Zugriffen (429), oEmbed geht weiter.
  Lehre: Ist das iPhone heiß (`thermalState` ≥ serious, z. B. nach langen Testreihen), rechnet `FusionService` absichtlich
  nicht und `testFusionDemoReplay` läuft in den Timeout → abkühlen lassen und wiederholen.
- 22.12.2026: **Version 3.3 (Build 26): Sonne auf den Pisten** (`../docs/features/sun.md`). `Core/Sun`: `SolarPosition`,
  `SunExposure` (Berghorizont je 60-m-Pistenstück in 72 Richtungen, einmal je Start im Hintergrund; feines Gelände Zoom 12,
  Berge ringsum aus den groben Kacheln Zoom 9–7 per `ElevationModel.coarseElevation`). `SunService` (`environment.sun`)
  rechnet nur, solange `.sunUpdates()` sichtbar ist. UI-Test-Argument `-sunTime <ISO 8601>`.
  Lehre: Umgerechnete Pistenlinien liegen auf dem gemalten Plan bis ~100 px daneben. Alles, was dort zu einer Piste gehört,
  an die Nummern hängen (`labels` in `ischgl.pistenplan.json`, aus dem Bild erkannt und von Hand geprüft; bei neuem
  Plan-Bild neu bestimmen). Version 3.4 (Build 27): Zeitregler (`SunTimePanel`, `SunService.preview`; nil = jetzt),
  geöffnet über den `SunChip`.
- 23.12.2026: **Version 3.5 (Build 28): Live-Crew** (`../docs/features/live-crew.md`, Server in `../server`). `Core/Crew/LiveCrew.swift`
  (Einladung, AES-GCM, Takt), `CrewLiveService`, `HTTPCrewTransport`, Ansichten in `Features/Profile/CrewLiveViews.swift`. Takt im
  Hintergrund kommt aus `TrackingService.onHeartbeat` (alle 3 s), die Position aus `AppEnvironment.sharedPosition` (nie aus einem
  Replay). URL-Schema `skitracker` in `Config/Info.plist`. UI-Test-Argument `-crewSample` (Beispiel-Server in der App).
  DEVICE-VERIFY: Senden mit gesperrtem Bildschirm über Stunden, Link nach dem Signieren mit Sideloadly.

- 23.12.2026: **Version 4.0 (Build 30): aufgeräumt, 25 Verbesserungen, Sperrbildschirm, Update-Knopf.** Aufbau: Berg = Übersicht /
  Pisten & Lifte / Navi, Verlauf = Tage / Bestwerte (mit Winter-Auswahl, `SkiSeason`), Profil = Ich / Crew, Pistenplan auf Heute
  (`AppRouter.mapMode`), Einstellungen nur über das Zahnrad, Entwickler-Werkzeuge nach 7× Tippen auf die Version
  (Startargument `-showDeveloperTools YES`). Neu: `Core/Status` (ischgl.com, Lawinen), `Core/Routing/WayHome`, `NavigationVoice`,
  `Core/Update`, `DayEdits` (Schema V5), `AutoBackupService`, `FinishedDayView`, Treffpunkt und Sturz in den verschlüsselten
  Crew-Daten, Ziel `SkitrackerWidgets` mit `Shared/` (Live-Aktivität). Bausteine: `FoldCard`, `.pressable` (nur Antippbares hat einen
  Schatten). Unit-Tests auf dem Mac gelaufen (siehe nächster Punkt), UI-Tests nur angepasst und kompiliert.
  DEVICE-VERIFY: Signieren mit Erweiterung, Takt am Sperrbildschirm, Ansagen in der Tasche, blasse Linien auf der echten Karte.
- 23.12.2026: **Unit-Tests ohne iPhone und ohne Simulator:** Eine Kopie des Projekts läuft als Mac-Catalyst-App
  (`build/night/`, nicht im Repo: `macsync.py` ersetzt MapLibre durch die schematische Karte, `m.sh test -only-testing:SkitrackerTests`,
  `shots.sh` zeichnet Bildschirme per CPU in Dateien). Nur Ersatz, wenn das iPhone fehlt: Sensoren, Hintergrund, echte Karte und
  UI-Tests gehen dort nicht. In den Bildern fehlen Schalter und Menüs, Navigationstitel sind weiß (Eigenheit des Prüfstands).
- 23.12.2026: **Version 4.1 (Build 31–33): Hütten als Ziel, Bestzeit-Vergleich, Heimweg ohne Fehlalarm.** `ResortPlace`
  (`ischgl.pois.json`, neu holen mit `Tools/fetch_pois.py`), `NavigationService.nearest(of:)`, `Core/Analysis/PisteComparison`,
  `AppEnvironment.startWayHome`, `LockScreenPace` (Takt am Sperrbildschirm),
  `FallDetector.hasRecovered` (Weiterfahren nimmt den Sturz-Hinweis zurück). `TechniqueTotals.compute` und das automatische Backup rechnen abseits des Main Actors.
  Lehre: Die Entwicklungs-VM stürzt unter Last mit einer Kernel-Panik ab (`pmap_page_protect`, Prozess `bluetoothd`): Builds
  mit `-jobs 3` und `nice`, nur ein Lauf gleichzeitig, Zwischenstände früh sichern.

- 23.12.2026: **Build 34: 4.x am iPhone getestet.** 293 Unit-Tests grün, jeder UI-Test auf 4.1 mindestens einmal grün (in drei
  Läufen, danach nur Texte und Tests geändert). Texte mit Anzahl über `Format.runs`/`Format.rides` („1 Abfahrt“).
  Lehren: Vor UI-Tests fragt iOS am iPhone nach dem Code („Timed out while enabling automation mode“). Während der UI-Tests
  darf niemand das iPhone benutzen (Tipps gehen verloren, Videos nehmen fremde Apps auf). `GroupPicker` ist kein
  `segmentedControl`; optionale Schritte (`if x.exists`) im Test immer mit einer Prüfung absichern. Im UI-Test ist der Abruf von
  ischgl.com aus (`-statusSample` zeigt Beispielwerte).
- 23.12.2026: **Build 35:** Grundsprache des Projekts ist Deutsch (`developmentRegion = de`; vorher schrieb iOS „25. Dec 2026 at
  18:45“). Geteiltes Scheme `Skitracker`, automatische Schemes aus: Xcode hatte sonst `SkitrackerWidgets` gestartet („Failed to
  show Widget“, die Erweiterung hat nur die Live-Aktivität). „Spitze“ und schnellster Punkt nennen dieselbe Zahl
  (`SpeedHeatmap.held`, `MapTrack.topSpeed`). Live-Aktivität am iPhone geprüft (`testLockScreenShowsSpeed`), ischgl.com und
  Lawinenstufe am iPhone mit echten Daten abgerufen.
- 23.12.2026: **Version 4.2 (Build 36):** Sonnen-Knopf wieder direkt auf Karte und Pistenplan (`SunButton`, das Ebenen-Menü ist
  weg, geblieben ist die Wahl des Skitags), Vollbild auf Heute (`TodayView.fullScreen`), Startort der Navi frei wählbar
  (`NavigationService.origin`, nil = eigener Standort; `StartPicker`, `SkiNetwork.entry(near:)`).
- 23.12.2026: **Build 37:** Update-Knopf bietet immer das Neueste: Jeder Build wird mit `Tools/publish_release.py` veröffentlicht,
  die App sieht beim Öffnen der Einstellungen frisch nach.
- 23.12.2026: **Version 4.3 (Build 38): Profile der Freunde, App-Symbol.** Freund antippen → `FriendProfileView` (heute, Winter, Kopf an
  Kopf). Werte als `CrewStats` verschlüsselt im `CrewProfile` (Server unverändert), berechnet in
  `AppEnvironment.refreshCrewStats`, live ergänzt in `ownCrewStats`. Crew-Karten (`.skicrew`) sind entfallen. App-Symbol „Berg mit
  Spur“ (Gregs Wahl) aus `Tools/make_app_icon.swift` als lose Dateien in `Resources/AppIcon` + `CFBundleIcons`.
  Lehre: Kein Symbol in den Asset-Katalog legen. `actool` startet dafür `AssetCatalogSimulatorAgent`, und Simulator-Programme
  hängen auf dieser VM beim Laden für immer (auch der Signatur-Dienst und das Veröffentlichen blieben dann stehen).
- 23.12.2026: **Version 4.4 (Build 39): Schalter „Barometer benutzen“** (Einstellungen → Aufzeichnung, Standard an).
  `VerticalTuning.usesBarometer` in Engine, `PowerPolicy` und `SensorSnapshot`, gesetzt in `TrackingService.applyBarometerSetting`
  (auch mitten am Tag), dazu `FusionService.usesBarometer`. Barometer-Ereignisse laufen weiter als Takt für Stand-Punkte, ihre
  Werte zählen nicht. Dabei behoben (betraf auch ein Barometer, das nicht reagiert): Stand-Punkte im Funkloch teilten einen Lift,
  und die Live-Zählung nahm ungeglättete GPS-Höhe (jetzt `DayAnalyzer.liveSegments`). Verhalten: `../docs/features/altitude.md`.
  309 Unit-Tests am iPhone grün; ein echter Skitag mit ausgeschaltetem Barometer steht noch aus.
- 24.12.2026: **Version 4.4 (Build 40): Messfehler behoben**, gleichzeitig mit Android 39.1: ungenaue GPS-Höhe schwächer gewichtet
  statt verworfen, `TrackingEngine.barometerRestarted()` nach App-Neustart, höchster Punkt erst nach dem Einschwingen, Tempo ohne
  Doppler über 10 s und nicht fürs Höchsttempo. In der Cloud geschrieben: Rechenkern unter Linux mit Swift 6.1 geprüft (75 Tests),
  Xcode-Build, 315 Unit-Tests am iPhone und die Veröffentlichung sind erledigt.
  Höchstens 3 Apps mit kostenloser Signatur: neben SideStore und Skitracker passt nur die Test-App **oder** der UI-Test-Runner.
  Nach dem Löschen der letzten App eines Kontos muss Greg ihm am iPhone neu vertrauen.
- 24.12.2026: **Version 4.5 (Build 41): Einstellungen mit Suche, Barometer standardmäßig aus, Tag neu berechnen.** Jede Zeile der
  Einstellungen ist ein `SettingsItem` (`SettingsView.row(_:)`), die Suche zeigt dieselben Zeilen (`SettingsItem.matching`); neue
  Einstellungen dort eintragen. „Entwickler“ ist wieder immer sichtbar (kein 7× Tippen, `-showDeveloperTools` entfällt), „Maximal“
  steht bei den Akku-Profilen. `DayEdits.gpsAltitudeOnly` und `DayRepository.setEdits(_:mode:for:)` rechnen einen Tag ohne Barometer
  oder als Test beim Gehen neu. Korrigierte Punkte immer über `DayEdits.adjust` holen, nicht über `trim`. 321 Unit-Tests am iPhone
  grün; UI-Tests angepasst und kompiliert, nicht gelaufen (kein Platz für den Runner neben SideStore und Skitracker). Ersatz zum
  Ansehen: vorübergehender Unit-Test, der Ansichten in ein `UIWindow` legt und mit `drawHierarchy` als PNG in die Dokumente schreibt.
- 24.12.2026: **Version 4.6 (Build 42–43): Sprünge auf der Karte der Abfahrt, Tempo im Höhenprofil.** `MapTrack.Parts.jumps` sind `JumpMark` (Ort +
  Flugzeit), nur auf der Karte einer Abfahrt, nie auf der des ganzen Tages (Build 43, Gregs Wunsch: dort
  nur die Spitze, `MapTrack.topSpeed` ohne `highlight`); die fusionierte Bahn bekommt sie über `MapTrack.fused(jumps:)`, denn
  ihre Punkte haben keine Bewegungsdaten (vorher fehlten sie dort). Technik einer Abfahrt immer über
  `MotionTechnique.analyze(_:in:)` rechnen: Der Punkt nach dem Ende trägt die letzte Sekunde. Neu `JumpsSection`; `RunProfileChart` und
  `DayProfileChart` mit bleibender Auswahl (`ChartTap` fürs Antippen, `chartXSelection` fürs Ziehen). `ischgl_technique_demo` hat 9 Sprünge,
  5 davon in Abfahrten (6 ohne Barometer), der Rest im Flachen bei Gehtempo danach. DEVICE-VERIFY: Antippen und Ziehen im Diagramm mit dem Finger (nur gezeichnet geprüft, kein UI-Test). 324 Unit-Tests am iPhone grün.

- 24.12.2026: **Versionen 4.7–4.81 (Build 44–121), ohne iPhone gebaut:** Greg war weg und wollte nur Code. Alles kompiliert für das Gerät
  (`build/compile.sh`, App und Tests, ohne Signatur), **am iPhone lief bis 4.80 kein Test**. Veröffentlicht
  ist erst wieder 4.81 (Build 121, 25.12.2026). Offen aus `Docs/PRUEFLISTE_4.x.md` (Unit-Tests am iPhone, Bildschirme ansehen, DEVICE-VERIFY). Inhalt: `DownhillRides` (Talfahrten), `LiftStops` (Lift steht), `SpeedGate`, `SpeedEstimator` nach Genauigkeit,
  `LocationFilter` mit Rückweg, `RecordingGuard` (Abbruch), `AutoStartRule` (Zonen), `RecordingQuality`/`DayExport`/`RecordingLog` (Tagesdetail
  „Daten“, Protokoll), `EmergencyLocator` (Notfall-Seite; Nummern im Skigebiets-Paket), `SkiTrip` (Urlaube), `RunDuel` (Meter für Meter),
  `LiftProgress` (Restzeit im Lift), `PisteTour` (Runde über neue Pisten), `PermissionsService.locationProblem` (Standort fehlt), `RunAnnouncement` (Ansage im Lift), `TopSpeedCheck` (Spitze gegen die Orte), `BatteryOutlook` (Akku reicht bis).
  `SegmentDetector.version` 4, `DayAnalyzer.version` 15. Höhe eines Tages immer über `DayAnalyzer.vertical` (mit Geländemodell) holen und
  `analyze` nur ungeprüfte Punkte geben (sonst bleiben die Höhenmeter der Aufnahme stehen). Regeln: GPS in Fahrt ohne Mindestabstand (sonst fehlen im Liegen die Punkte für den
  Sturz-Hinweis); eine Liste von Fahrten zeigt immer `DayRunsCards`, auch während der Aufnahme.
- 25.12.2026: **Logik-Tests als Mac-Programm:** `build/unit/run.sh [Filter]` (nicht im Repo) baut `Core`, Services und fast alle Unit-Tests ohne
  Simulator und iPhone; 428 Tests grün mit 4.80 (gut 5 min, mit Filter unter 1 min). Es fehlen Tests, die `AppEnvironment`, Farben oder Karten brauchen.
- 25.12.2026: **Build 121 am iPhone geprüft:** 439 Unit-Tests grün; ein vorübergehender Test zeichnet 25 Bildschirme samt laufendem Replay als PNG
  (`build/lookrun.sh`, Vorlage `build/look/ZZLookTests.swift`, nicht im Repo). Antippen und Ziehen, UI-Tests und Sensoren sind damit nicht geprüft.
- 25.12.2026: **Version 4.82 (Build 122): Pisten bewerten** (`../docs/features/piste-ratings.md`). `Core/Crew/PisteRating.swift` (`RatingBook`, `CrewRatings`),
  `RatingStore` (eigene), `CrewLiveService.syncRatings` (die der Crew, eigene Server-Route und eigene Datei `crew-ratings.json`), `Features/Ratings`. Alle Bewertungen
  zusammen immer über `AppEnvironment.crewRatings` holen (mit Alex, solange er mitfährt). 452 Unit-Tests am iPhone grün, neue Bildschirme dort gezeichnet; der UI-Test
  `testRatings` ist nur kompiliert (kein Platz für den Runner). DEVICE-VERIFY: Austausch zwischen zwei echten Handys.
- 25.12.2026: **Version 4.83 (Build 123): aufgeräumt, Sterne gleich nach der Abfahrt, schneller.** Alle Seiten am iPhone gezeichnet und verglichen.
  Skitage in Ansichten **immer** mit `await repository.track(of:)` laden (Punkte, Abschnitte, neben dem Hauptthread, letzter Tag bleibt im Speicher), viele Tage
  vorher mit `prepareSegments(of:)`; `points(of:)` und `vertical(of:)` blockieren und sind für Dienste und Tests. `Resort` schlägt Pisten und Lifte nach Gruppe nach.
  Gemessen mit 24 Tagen zu je rund 14 000 Punkten (optimiert gebaut): Skitag öffnen hängt 100 statt 390 ms, Tabs rund 50 statt 110 bis 190 ms.
  `SettingsView.row(_:)` gibt absichtlich `AnyView` zurück: Der verschachtelte Typ aller Zeilen ließ die App beim Öffnen abstürzen (Stapelüberlauf).
  457 Unit-Tests am iPhone grün, UI-Tests nur kompiliert. DEVICE-VERIFY: Zahl der Sterne-Knöpfe in der Mitteilung, Sterne am gesperrten Bildschirm.
- 25.12.2026: **Version 4.84 (Build 126 und 127), ohne iPhone gebaut** (Greg war weg): `GoalSearch`, `NavigationService.recentGoals`, Sterne und „zu“ auf den Pistenkacheln,
  Pistenblatt ohne doppelte Werte, `AnyTransition.swap` (Altes sofort weg, damit beim Wechsel Lift/Piste nichts übereinanderliegt). Kompiliert, Rechen-Tests
  am Mac grün. Build 127: Tagesblatt als eigene Ansicht `DayPanel` (beim Ziehen wird nur die Höhe neu gerechnet), `TrackingService.summary` gespeichert statt
  bei jeder Abfrage gerechnet, `MonthGroup` für die Liste der Skitage. **Nicht veröffentlicht:** Erst am iPhone alle Tests laufen lassen und Navi, Pistenblatt, Pistenkacheln, „Heute offen“, die Tafel, das Ziehen des Tagesblatts und die Monate im Verlauf ansehen.
- 25.12.2026: **Version 4.85 (Build 128 und 129): Sprünge werden erkannt** (Gregs Meldung: „es werden keine Sprünge erkannt“). Ursache: Jeder Messwert musste 0,25 s lang
  unter 0,35 g liegen, ein Ausreißer brach den Flug ab. Neu `JumpDetector` (Median, Mittelwert, Landung). Geprüft an den Rohaufnahmen auf dem Mac (nicht im Repo).
  Dazu `DayJumps` (Karte im Skitag). Auf Ski und am iPhone noch nicht geprüft. Android hat dieselbe alte Regel (`MotionFeatures.kt`), beim nächsten Sync übernehmen.
- 25.12.2026: **4.85 (Build 130): flüssiger** (Gregs Schwerpunkt: UI und Reaktion, keine neuen Funktionen). `LiveEvaluation` rechnet ab 4000 Punkten neben dem Hauptthread
  (am Mac gemessen: 1,5 ms je 4000 Punkte, 10 ms bei 25 000, alle 3 s). Die Karte bekommt während der Aufnahme nur die letzten zwei Abschnitte neu (`MapTrack.split`, Quelle
  `track-open`). Bilder zum Teilen entstehen erst nach der Öffnen-Animation. Am iPhone noch nicht angesehen: Spur während der Aufnahme (Farben, Übergang, Lift gestrichelt).
- 25.12.2026: **4.85 (Build 131): Seiten am Mac angesehen.** Neues lokales Werkzeug `build/mac/all.sh ["Namensteile" …]` (nicht im Repo): übersetzt dieselben Quellen für
  Mac Catalyst (ohne Simulator) und zeichnet alle Seiten nach `build/mac/out`. Statt MapLibre die vereinfachte Karte; Glas-Leisten (Titel, Tabs) und Schatten an Kapseln
  sind in den Bildern falsch, Aufteilung und Texte stimmen. Danach behoben: Dauer immer mit „min“/„h“ (`Format.duration`, laufende Uhr `Format.timer`), ein Höchsttempo
  überall (`DayAnalyzer.version` 16, `TrackingService.topSpeed`), Kante auf „Tage“, einzelne Wetterstunde, Diagramm mit einem Balken, „Was ist neu“ nach Version.
- 25.12.2026: **4.85 (Build 132): Kartenknöpfe nur ganz.** `ControlColumn.capacity(in:)` zählt, wie viele Knöpfe zwischen Umschalter und Tafel passen; der Rest ist im Vollbild.
  Titel „Das war dein Tag“ einzeilig, sonst ragt der Marker-Strich über das letzte Wort.
- 25.12.2026: **4.85 (Build 133): Uhrzeiten einheitlich.** Uhrzeit immer über `Date.clockTime` („09:57“, nie `.shortened`, das schreibt „9:57“), am Skigebiet weiter
  `SunText.time` (Zeitzone des Gebiets). Wetterquelle an der Karte kurz, die Lizenz steht unter „Quellen und Lizenzen“.

- 26.12.2026: **Version 4.86 (Build 134): Farben und App-Symbol „Plakat 1936“** (Gregs Wunsch: auf `main` nur Farben und Logo, das ganze Design im Branch
  `design/plakat-1936`). Die Namen in `Theme` bezeichnen Rollen: `cobalt` ist Gletscherblau, `violet` Rot, `marker` Eisblau. Rot heißt jetzt auch „Abfahrt“ und
  „rote Piste“: Unbekannte Pisten nie mit `Theme.run` füllen, Sonne auf der Karte immer `Theme.sunMark`. Alle 481 Unit-Tests am iPhone grün, Seiten dort gezeichnet.
- 26.12.2026: **Version 4.87 (Build 135): Plakatfarben kräftiger** (Gregs Wunsch „noch präsenter“). `Theme.band` hinter `TabHeader` und oben in `AppBackground`, kräftige Tafeln
  mit `Theme.onAccent` (`BigNumber.unitColor`, `FigureLabel.labelColor`), `StatTile.fill`, `TileGrid(tinted: false)` auf kräftigen Tafeln, `DayRelief(onRed:)`. 483 Unit-Tests am iPhone grün,
  Seiten dort gezeichnet. Offen: Farben in der Sonne.
  Lehre: Zeichnet `build/mac` zwei Haupt-Tabs direkt nacheinander, bleibt der zweite leer; je Gruppe nur einen Tab (`build/mac/draw.sh` zeichnet ohne neu zu bauen).
- 26.12.2026: **Version 4.88 (Build 136): leichte Verläufe „Gletscherlicht“** (Gregs Wahl aus vier Entwürfen). Flächen immer mit `Theme.gradient(_:)` füllen, Köpfe und Seiten mit
  `Theme.sky(_:)`; die zwei Stufen je Farbe stehen in `Theme.shades(_:)`, `ContrastTests` prüft beide Enden. `StickerShape`, `CapsuleSticker`, `IconBadge` und `RoundIconButtonStyle`
  machen es selbst. Schrift, Linien und Ränder bleiben einfarbig. `Theme.cta` ist entfallen.
- 26.12.2026: **Version 4.89 (Build 137): Restaurants und WCs auf der Karte, Kartenmenü, „Hierhin navigieren“.** `PlacePins` (Maße, Antippen) gilt für beide Karten,
  `MapOverlays.places` sagt, was gezeigt wird (`AppEnvironment.placesOnMap`). Hütte oder WC öffnet `PlaceSheet` im selben Blatt wie eine Piste (`elementSheet(place:)`).
  Alle Kartenknöpfe stehen in `MapMenu` (neuer Knopf = neue Zeile in `TodayView.mapMenu`, Ebenen als `MapLayerToggle`); `ControlColumn` und `MapControls` sind
  entfallen. Eigener Standort auf Abruf: `AppEnvironment.currentLocation()`, `ownLocation` ist auf „Heute“ ohne Aufnahme leer. Ziel an die Navi: `AppRouter.plan(to:)`.
  Startargument `-mapMenuOpen YES`. Antippen und Lage auf der echten Karte am iPhone geprüft (`build/lookmap.sh`, nicht im Repo), UI-Tests nur kompiliert.
  Lehre: Beim Zeichnen am iPhone `window.isUserInteractionEnabled = false` setzen, sonst verschieben Finger am Gerät die Karte.
- 26.12.2026: **4.89 (Build 138): Auswertung beim Beenden im Hintergrund.** Knöpfe in der App beenden mit `await tracking.finish()` (Auswertung neben dem Hauptthread, `isFinishing`),
  `stop()` wertet sofort aus und bleibt für Siri, Auto-Stopp und das Ende eines Replays. Am Mac
  gemessen (optimiert, 14 160 Punkte): Der Hauptthread steht 16 statt 53 ms. `TileLayout` merkt sich die Zeilenhöhen, `HistoryView` rechnet Tage, Urlaube und
  Monate einmal je Zeichnen.
- 26.12.2026: **4.90 (Build 139): vier Verbesserungen von Android übernommen** (`1fc76c4`, `eedce0b`, `f782a90`, `f8cd594`). `DistanceCheck` vergleicht die Strecke
  alle 30 s mit der Luftlinie (Tag in `TrackingEngine`, Abschnitte in `SegmentDetector.makeSegment`), gespeicherte Tage werden dafür nicht neu ausgewertet.
  `PowerPolicy.Tuning.allowsLiftThrottle` ist im Testmodus Gehen aus. `EmergencyPanel` warnt ab 10 min (`EmergencyLocator.staleAfter`).
  **In der Cloud geschrieben:** `Core/` ist dort mit Swift 6.2 unter Linux gebaut (Fusion, Navi und Crew ausgenommen), 87 Tests grün, dabei die Ischgl-Replays.
  `NavigationService.update` ignoriert Orte außerhalb des Skigebiets. `EmergencyView`, `NavigationService` und die ganze App sind noch nicht gebaut. Am Mac nachholen: bauen, alle Tests, IPA und Release.
- 26.12.2026: **4.92 (Build 141): Pistenlänge wie im Höhenprofil.** `facts(forPisteGroup:profile:)` nimmt Länge und Höhen vom längsten Profil statt der
  Summe aller Wege. In der Cloud geschrieben, `ElementStatsTests` und `PisteProfileTests` dort grün (Swift 6.2, Linux); die App selbst ist noch nicht
  gebaut. Am Mac zusammen mit 4.90 und 4.91 nachholen.
- 26.12.2026: **4.91 (Build 140): Bestzeit nur aus fast ganzen Fahrten.** `ElementStats` vergleicht mit `PisteProfile.fullLength` (längste durchgehende Abfahrt,
  mindestens 80 %), vorher reichte die halbe übliche Strecke. In der Cloud geschrieben, `ElementStatsTests` dort grün (Swift 6.2, Linux);
  `ElementDetailSheet` und die App noch nicht gebaut, zusammen mit 4.90 am Mac nachholen.

- 28.12.2026: **4.93 (Build 142): Restaurants und Snowboard-Kurs von Android übernommen**, dazu Tafel klein bei offenem Kartenmenü, Verlauf unter der
  Statusleiste, „Kein Weg zu …“. `Core/Learn` (Texte, Abläufe, Körper), `Features/Learn` (alles in `Canvas`; die Zeit steht in `DrillClock`, nur wer sie im `body`
  liest, zeichnet sich in jedem Bild neu), `LearnStore`; `ResortRestaurant`/`RestaurantList` (Core), `Features/Restaurants`. Alle Unit-Tests am iPhone grün, damit sind auch
  4.90 bis 4.92 am Mac gebaut und am iPhone getestet. Neue Seiten am iPhone gezeichnet, Animation dort mit 60 Bildern je Sekunde. Antippen und UI-Tests nicht geprüft.
- 28.12.2026: **4.94 (Build 143): Vollbild zeigt nur noch Karte oder Pistenplan und ein Kreuz** (Gregs Wunsch). Neues über der Karte gehört in den
  `else`-Zweig von `TodayView.body`, nicht ins Vollbild. `ResortMap.showsOrnaments` blendet die Zeichen von MapLibre aus, `PistePlanView.fillsScreen` lässt den Plan
  immer die Fläche füllen. Startargument `-mapFullScreen YES`. Unit-Tests am iPhone grün, Vollbild dort gezeichnet, UI-Test nur kompiliert.

- 28.12.2026: **4.95 (Build 144): Skitag zu Strava** (`../docs/features/strava-export.md`). `Core/Analysis/FITActivity` schreibt den Tag als FIT-Datei (Garmins Format, nur dort
  steht die Sportart für Strava lesbar), `Features/Share/StravaExportView` legt sie in „Dateien → Skitracker → Strava“ ab und öffnet Stravas Upload-Seite. Kein direktes
  Hochladen: Stravas Schnittstelle braucht ein bezahltes Abo, Greg will dafür nichts ausgeben. 525 Unit-Tests am iPhone grün, Seiten dort gezeichnet, Datei mit Garmins
  `garmin-fit-sdk` geprüft. Offen: Hochladen mit echtem Konto, Schritt in `testShareReplayAndSignatureWarning` nur kompiliert.
- 28.12.2026: **4.96 (Build 145): Unmögliche GPS-Werte zählen nicht** (`../docs/features/tracking.md`, `altitude.md`, gleichzeitig mit Android 4.94 Build 143.1). `LocationFilter`
  (Ortssprünge), `DopplerCheck` (Tempo gegen den Weg der letzten 4 s), `VerticalEstimator` und `VerticalReanalysis.withoutJumps` (Höhe), Tage werden einmal neu ausgewertet.
  **In der Cloud geschrieben:** `Core/` dort mit Swift 6.2 unter Linux gebaut, `SkitrackerTests/Tracking` grün (98 Tests, ohne `WalkingTestModeTests` und die Fusion).
  Am Mac nachgeholt: gebaut, alle 530 Unit-Tests am iPhone grün, UI-Tests nur kompiliert (kein Platz für den Runner). DEVICE-VERIFY: echter Skitag mit GPS-Störungen.
- 29.12.2026: **4.97 (Build 146): KI-Technikanalyse als Testfeature** (`../docs/features/ai-technique.md`, gleichzeitig mit Android 4.94 Build 143.5, Gregs Wunsch).
  `Core/Coach/`, `Infrastructure/Coach/`, `CoachService`, `Features/Coach/`. Neu in den Info.plist-Einträgen: Kamera und Dateityp `.skiclip`.
  **In der Cloud geschrieben:** `Core/Coach` (13 Tests), `ClockProbe` und `HeliumClient` (gegen einen Testserver) unter Linux mit Swift 6.2 geprüft. Kamera, Videoexport,
  `CoachService` und die Ansichten sind noch nicht gebaut. Am Mac nachholen: bauen, alle Tests, IPA und Release.
- 29.12.2026: **4.98 (Build 147): Normales Video auswerten** (KI-Technikanalyse, `../docs/features/ai-technique.md`, gleichzeitig mit Android 143.7). `PhotosPicker` ohne neue
  Berechtigung. `CoachEntry` neu nur mit optionalen Feldern erweitern, sonst sind gespeicherte Clips nicht mehr lesbar. DEVICE-VERIFY: HDR- und Zeitlupen-Videos.
- 29.12.2026: **4.99 (Build 148): Clip geht von selbst an den Freund** (KI-Technikanalyse, `../docs/features/ai-technique.md`, gleichzeitig mit Android 143.8).
  `Core/Coach/ClipPost.swift` (Stücke, Verschlüsselung), `ClipExchange.swift` (Warteschlange), Server `../server/`. Unter Linux mit swift-crypto getestet (6 neue Tests).
  DEVICE-VERIFY: Verkleinern auf 720p, Weiterlaufen nach dem Sperren, Mitteilung antippen.
- 30.12.2026: **5.00 (Build 149): Messwerte zu importierten Videos**, Schalter auf der Clip-Seite, standardmäßig aus (KI-Technikanalyse, gleichzeitig mit Android 143.13).
  `Core/Coach/VideoTime.swift` liest die Aufnahmezeit aus MP4/MOV. DEVICE-VERIFY: echte Videos von iPhone und Android, auch in Zeitlupe.
- 30.12.2026: **5.01 (Build 150): Überschriften ohne Strich und Symbol, eigenes Profilbild** (`../docs/features/crew.md`, gleichzeitig mit Android 143.15, Gregs Wunsch).
  `markerMark`, `MarkerStroke` und `AppRouter.*Page.doodle` sind entfallen. `Services/ProfilePhotoStore.swift`, Avatar von dir selbst immer über `RiderAvatar`.
  In der Cloud geschrieben, nur von GitHub gebaut. Am Mac nachholen: `ProfilePhotoTests`, Bild wählen am iPhone ansehen.
- 30.12.2026: **5.02 (Build 151): Freunde statt Crews** (`../docs/features/live-crew.md`, gleichzeitig mit Android 143.16, Gregs Wunsch). Jede Freundschaft ist auf dem
  Server eine eigene „Crew“ mit zwei Mitgliedern; `CrewLiveService.connections` hält alle, `friends` ist die Liste ohne Doppelte (`CrewProfile.pid`). Die alte
  Mitgliedschaft wird beim ersten Start übernommen. Freunde mit Profilbild immer über `RiderAvatar(rider:size:)`. Im Code heißt es weiter `Crew…`, sichtbar überall „Freunde“.
  In der Cloud geschrieben, Logik unter Linux mit Swift 6.3 getestet (32 Tests) und gegen den echten Server-Code. Am Mac nachholen: alle Unit-Tests,
  `CrewLiveUITests`, Einladen und Annehmen zwischen zwei Geräten.
- 31.12.2026: **5.03 (Build 152): Sonnige Pisten mit Wetter** (`../docs/features/sun.md`, gleichzeitig mit Android 143.17, Gregs Wunsch). `SunService.cover` sagt, ob Wolken
  oder Nebel die Sonne verdecken; Karte und Pistenplan nehmen immer `environment.sunOverlay`, nie `sun.snapshot`. Schalter `SunService.usesWeather`, Standard an.
  In der Cloud geschrieben, am iPhone noch nicht getestet. Am Mac nachholen: alle Unit-Tests, `testSunOnMapAndPlan`, `testSunTimeSlider`.
- 31.12.2026: **5.04 (Build 153): gemeinsame Versionsnummer mit Android** (Gregs Wunsch, `../SYNC.md` → „Versionsnummern“). Die Update-Suche liest 100 statt 20
  Releases, weil die Android-Versionen in derselben Liste stehen.
- 1.1.2027: **5.06 (Build 155): KI-Technikanalyse unter Berg → Übersicht** statt unter „Entwickler“ (Sync von Android 5.05, `../docs/features/ai-technique.md`).
  In der Cloud geschrieben, nur GitHub hat es gebaut. Am Mac nachholen: alle Unit-Tests, Berg → Übersicht ansehen.
- 1.1.2027: **5.08 (Build 157): Webcams, Wetter für zehn Tage, Zeitvergleich mit Freunden, Fotos am Skitag** (`../docs/features/webcams.md`, `weather.md`, `friend-times.md`,
  `day-photos.md`, auf beiden Apps gleichzeitig, Gregs Wunsch). `PisteTimeStore` und `DayPhotoStore` hängen am `AppEnvironment`; Bestzeiten reisen in `RatingBook.times`.
  In der Cloud geschrieben, `PisteTimeTests` unter Linux mit Swift 6.2 grün, App nur von GitHub gebaut. Am Mac nachholen: alle Unit-Tests, Kamera und Foto-Auswahl am iPhone.
- 2.1.2027: **5.10 (Build 159): Oberfläche aufgeräumt** (Gregs Wunsch, gleichzeitig mit Android, `../docs/features/map.md`). Bergschattierung ist ein Bild (`MapStyle.Hillshade`) statt
  Höhenkacheln, Kompass über `compassTop` unter den Knöpfen, `Features/Today/ToolsView.swift` mit dem Knopf „Tools“. Kartenquellen nur noch in den Einstellungen.
  Unter Windows geschrieben, nur von GitHub gebaut. Am Mac nachholen: alle Unit-Tests, am iPhone Bergschattierung, Kompass bei gedrehter Karte und „Tools“ ansehen.
- 2.1.2027: **5.11 (Build 160): Ferienwohnung und Busplan** (Gregs Wunsch, gleichzeitig mit Android, `../docs/features/bus.md`). `HomeStore` am `AppEnvironment`, `BusPage`, `BusPlan`.
  Die echte Adresse der Wohnung nie ins Repo schreiben (öffentlich). In der Cloud geschrieben, `BusPlanTests` unter Linux mit Swift 6.2 grün, App nur von GitHub gebaut.
  Am Mac nachholen: alle Unit-Tests, am iPhone Adresssuche, Marker und Tab „Bus“ ansehen.
- 2.1.2027: **5.12 (Build 161): Ferienwohnung auf der Karte setzen, ganze Fahrpläne, Alex in den Einstellungen** (Gregs Wunsch, bis auf Alex gleichzeitig mit Android,
  `../docs/features/bus.md`, `crew.md`). `HomeMapPicker`, `BusTimetables`, `BusPlan.timetable`, `ResortMap(area:)`. In der Cloud geschrieben, `BusPlanTests` unter Linux grün.
  Am Mac nachholen: alle Unit-Tests, am iPhone Kartenwahl, Tabelle und Schalter ansehen.

## Offene Fragen

Derzeit keine. Gregs Antworten vom 5.12.2026 stehen in `Docs/PLAN.md` Abschnitt 11.
Neue Fragen hier sammeln.
