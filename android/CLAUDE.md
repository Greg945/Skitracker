# CLAUDE.md – Skitracker Android

> Gilt für die **Android-App in `android/`**. Pfade unten relativ zu `android/`.
> Für das ganze Repo (iOS + Android, Sync-Ablauf) gilt zusätzlich die [`CLAUDE.md`](../CLAUDE.md) im Hauptordner.

Native Android-Version der Ski-Tracking-App. Sie macht **dasselbe wie die iOS-App** (`../ios/`), wird aber
eigenständig in Kotlin entwickelt. Was eine Funktion tun soll, steht plattformneutral in `../docs/features/`.
Der iOS-Code ist die **Referenz-Implementierung**: Schwellwerte, Algorithmen und Dateiformate von dort übernehmen,
nicht neu erfinden.

Sprache: Mit Greg auf Deutsch sprechen. Code, Bezeichner und Commit-Messages auf Englisch (Präfix `[android]`).
Texte in der App auf Deutsch in `app/src/main/res/values/strings.xml`.

## Stand

- 18.12.2026: **Erster Sync iOS → Android** (Version 0.2, Build 4), Stand iOS 2.0 (Build 9). Alle Funktionen aus
  `../docs/features/` portiert: Aufzeichnung als Vordergrunddienst, Abschnitte, Pisten-Zuordnung, Analyse, Technik,
  Karte (MapLibre, gleiche PMTiles), Saison, Tag- und Fahrt-Detail, Berg, Pisten-/Lift-Detail, Wartezeiten, Wetter,
  Sturz-Hinweis, Akku-Profile, Auto-Start/-Stopp, Backup, Teilen-Bild, Tag abspielen, App Shortcuts, Testmodus,
  „Sensoren live“. `:core`-Tests grün (37), `:app:assembleDebug` baut.
- 18.12.2026: **Erster Test auf dem Redmi** per USB/adb vom Windows-PC (Build 5). Karte mit PMTiles, Live-Sensoren,
  Replay-Tag und Vordergrunddienst laufen. Das Redmi hat **kein Barometer**: Höhe nur aus GPS, deshalb eigene
  Hysterese `gpsOnlyAltitudeHysteresis` (8 m), getestet mit `GpsOnlyAltitudeTest`. Noch offen: echter Tag am Berg,
  Auto-Start-Mitteilung, MIUI-Akkusparmodus bei langer Aufzeichnung.
- Debuggen am Handy: Android-SDK auf Gregs Windows-PC unter `%LOCALAPPDATA%\Android\Sdk` (adb in `platform-tools`),
  Repo in `C:\Users\winde\Projekte\Skitracker`, JDK 21 (`C:\Program Files\Eclipse Adoptium\jdk-21.0.9.10-hotspot`).
  Bauen: `gradlew.bat :app:assembleRelease`, installieren: `adb install -r app\build\outputs\apk\release\app-release.apk`
  (Xiaomi fragt beim Installieren über USB am Handy nach). Debug-APKs aus der Cloud haben einen anderen Schlüssel
  als die vom PC; Wechsel nur mit Deinstallieren (Daten weg, vorher Backup).
- 22.12.2026: **Zweiter Sync iOS → Android** (Version 0.4, Build 12), Stand iOS 3.1 (Build 21): Sensorpläne und
  IMU-Rohdaten (`TYPE_GAME_ROTATION_VECTOR`, 25/50/100 Hz), Sensorfusion je Abfahrt (`core/fusion/`, `FusionService`),
  Schwünge mit Karte nach Kurvenlage, Geländemodell, Akku-Messung je Plan, automatisch sparen, Höhe mit
  Barometer-Prüfung (`VerticalEstimator`, GPS-Modus 4 m Hysterese, Trackpunkte v4/v5), Redesign „Kobalt & Violett“
  mit vier Tabs (Heute, Berg, Verlauf, Profil), Navi (`NavigationService`) und Crew (`CrewStore`). `:core`-Tests grün (99).
- 22.12.2026: Nachgezogen (Build 13–17): Heute-Tafel mit Live · Fahrten · Technik, Tagesdetail als Karte mit ziehbarem
  Blatt (`DayDetailSheet.kt`), Fusion A/B (`FusionCompareScreen.kt`), Höhenquelle in „Sensoren live“.
- 23.12.2026: **Live-Crew** (Version 0.5, Build 20), gleichzeitig mit iOS gebaut: `core/crew/LiveCrew.kt`, `CrewLive.kt`,
  `HttpCrewTransport.kt`, `QrCode.kt` (eigener QR-Code statt Bibliothek), `infrastructure/CrewLocation.kt`, `features/crew/`.
  Auf Gregs Mac gebaut (JDK in `~/.local/jdk`, SDK in `~/Library/Android/sdk`). Ansichten nur als Bild geprüft, noch nicht
  auf einem Handy: Link öffnen, Senden bei gesperrtem Bildschirm, MIUI-Akkusparmodus.
- 25.12.2026: **Zehnter Sync iOS → Android** (Version 4.85, Build 133), Stand iOS 4.85. Bis 4.81 am Redmi installiert, alles danach
  nur mit `:core`-Tests und Build in der Cloud geprüft.
- 26.12.2026: **Elfter Sync, in beide Richtungen** (Version 4.90, Build 139): Farben „Plakat 1936“, App-Symbol, Restaurants und WCs auf der Karte, Kartenmenü,
  „Hierhin navigieren“, Beenden im Hintergrund. `:core`-Tests und Build in der Cloud, noch nicht am Gerät angesehen. Der Snowboard-Kurs blieb zunächst nur hier.
- 28.12.2026: **Zwölfter Sync, in beide Richtungen** (Version 4.93, Build 142): Navi-Start auf der Karte antippen, Standort-Knopf im Pistenplan, Musik leiser bei
  Ansagen, Sensor-Labor (`features/sensorlab/`, `infrastructure/LabSensorReader.kt`), Replay-Diagnose. Restaurants und Snowboard-Kurs gibt es jetzt auch auf iOS;
  die Restaurant-Daten liegen seither bei den anderen Paketdaten unter `ios/`. `:core`-Tests (370, 1 übersprungen) und Build auf Gregs Mac, APK in
  `build/Skitracker-4.93.apk`. Die neuen Ansichten sind noch auf keinem Handy angesehen.
- 28.12.2026: **4.94 (Build 143)**, gleichzeitig mit iOS: Vollbild zeigt nur Karte oder Pistenplan und ein Kreuz, ohne Systemleisten (`HideSystemBars`).
  Gebaut und `:core`-Tests grün, noch auf keinem Handy angesehen. APK in `build/Skitracker-4.94.apk`.
- 28.12.2026: **Band-Test** (4.94, Patch 2, `docs/features/band-test.md`): Huawei Band gleichzeitig mit dem Handy aufzeichnen. Mit dem
  echten Band zu Hause geprüft (143.2, 83 s, keine Lücken); 143.3 erkennt den Sitz am Bein selbst. Auf der Piste noch offen.
- 29.12.2026: **KI-Technikanalyse** als Testfeature (4.94, Patch 5, `docs/features/ai-technique.md`), gleichzeitig mit iOS 4.97. Neu: CameraX und Media3 (beide AndroidX).
  Build und `:core`-Tests in der Cloud grün, noch auf keinem Handy und noch nie mit echtem Gemini-Schlüssel ausprobiert.
- 29.12.2026: **Huawei Band als Anzeige** (4.94, Patch 9, `docs/features/band-display.md`): zweiter Modus neben dem Band-Test, Live-Werte per
  Broadcast an „Gadgetbridge IMU“, Tasten blättern. Patch 10: Zifferblatt „ski-kombi“ (Temperatur statt Strecke). Am echten Band noch nicht geprüft.
- 30.12.2026: **Flüssiger** (4.94, Patch 14): Die Karte von „Heute“ liegt als `MainMap` im Hauptgerüst (`RootScreen`) und wird beim Seitenwechsel nur
  versteckt und angehalten, nie aus dem Fenster genommen (MapLibre wirft dabei alles weg). Berechnete Werte aus Skitagen merkt `DayValueCache`.
  GitHub baut und veröffentlicht `assembleRelease` (vorher Debug, das ist langsamer), ohne R8, mit demselben Schlüssel.
- 30.12.2026: **Überschriften ohne Strich und Symbol, eigenes Profilbild** (4.94, Patch 15, gleichzeitig mit iOS 5.01): `infrastructure/ProfilePhoto.kt`,
  Avatar von dir selbst immer über `RiderAvatar`. In der Cloud gebaut, noch auf keinem Handy angesehen.
- 30.12.2026: **Freunde statt Crews** (4.94 Build 143.16, gleichzeitig mit iOS 5.02, `../docs/features/live-crew.md`). Jede Freundschaft ist auf dem Server eine eigene
  „Crew“ mit zwei Mitgliedern; `CrewLive` hält alle Verbindungen und liefert eine Freundesliste ohne Doppelte (`pid`). Die alte Mitgliedschaft wird beim ersten Start
  übernommen. Im Code heißt es weiter `Crew…`, sichtbar überall „Freunde“. `:core`-Tests grün, dazu gegen den echten Server-Code; noch nicht am Gerät.
- 31.12.2026: **Sonnige Pisten mit Wetter** (4.94 Build 143.17, gleichzeitig mit iOS 5.03, `../docs/features/sun.md`): `SunService.cover`, für Karte und Plan
  immer `rememberSunOverlay()`, Schalter `sunWeather` (Standard an). `:core`-Tests und Build in der Cloud, noch nicht am Gerät.
- 31.12.2026: **Snowboard-Kurs auf dem Huawei Band** (4.94 Build 143.18, `../docs/features/band-course.md`): Animationen als Zifferblatt, `core/band/BandCourse.kt`
  (Ablauf, mit nachgebautem Band getestet), eigener Vordergrunddienst `BandCourseForegroundService`. 143.20: gespiegelte Zifferblätter für Goofy (`G….hwt`). Am echten Band noch nicht geprüft.
- 31.12.2026: **Seiten merken sich ihre Stelle** (4.94 Build 143.19): `RootScreen` hält je geöffneter Seite (`Navigator.Entry.id`) und je Tab den Zustand in einem
  `SaveableStateHolder`. Neue Bildschirme: Filter und Aufgeklapptes mit `rememberSaveable`, scrollbare Seiten mit `PageScroll` oder `rememberPageScroll()`
  (findet die Stelle auch wieder, wenn der Inhalt erst nachlädt). Mit Robolectric geprüft, noch nicht am Gerät.
- 31.12.2026: **5.04 (Build 153): gemeinsame Versionsnummer mit iOS** (Gregs Wunsch, `../SYNC.md` → „Versionsnummern“), keine Patch-Nummern mehr.
- 1.1.2027: **5.05 (Build 154)**: KI-Technikanalyse und Huawei Band stehen unter Berg → Übersicht statt unter „Entwickler“ (`features/band/BandScreen.kt`). Noch nicht am Gerät.
- 1.1.2027: **5.06 (Build 155): Sync mit iOS 5.04**. Strava-Export (`core/analysis/FitActivity.kt`, `infrastructure/StravaFiles.kt`, `features/share/StravaExportScreen.kt`),
  Blickrichtung auf Karte und Pistenplan (`core/geo/Compass.kt`, `infrastructure/HeadingSensor.kt`, `FollowMode.HEADING`; der Kompass geht an Compose vorbei direkt an `MapHolder.refreshMe`),
  Freunde am Berg auf „Heute“, Sonnenstunden, Gegenanstiege, „Von Hand korrigiert“. Noch nicht am Gerät: Kegel und Mitdrehen ansehen, Datei im Browser bei Strava auswählen.
- 1.1.2027: **5.08 (Build 157): Webcams, Wetter für zehn Tage, Zeitvergleich mit Freunden, Fotos am Skitag** (`../docs/features/webcams.md`, `weather.md`, `friend-times.md`,
  `day-photos.md`, auf beiden Apps gleichzeitig, Gregs Wunsch). `PisteTimeStore` und `DayPhotos` hängen an `SkitrackerApp`; Bestzeiten
  reisen in `RatingBook.times`. Noch nicht am Gerät: Kamera, Foto-Auswahl, Webcam-Links.
- 2.1.2027: **5.10 (Build 159): Oberfläche aufgeräumt** (Gregs Wunsch, gleichzeitig mit iOS, `../docs/features/map.md`). Bergschattierung ist ein Bild (`MapStyle.Hillshade`) statt
  Höhenkacheln, Kompass über `compassTop` unter den Knöpfen, `features/today/ToolsScreen.kt` mit dem Knopf „Tools“, Berg → Übersicht wie auf iOS. `LinkRow` liegt im Designsystem;
  `detail` nur für einen Zustand. Kartenquellen nur noch in den Einstellungen.
- 2.1.2027: **5.11 (Build 160): Ferienwohnung und Busplan** (Gregs Wunsch, gleichzeitig mit iOS, `../docs/features/bus.md`). `HomeSettings` im `SettingsStore`, `BusPage`, `BusPlan` in `:core`.
  `SegmentTabs` ohne Symbole ab vier Tabs. Die echte Adresse der Wohnung nie ins Repo schreiben (öffentlich). Noch nicht am Gerät: Adresssuche, Marker, Tab „Bus“.
- 2.1.2027: **5.12 (Build 161): Ferienwohnung auf der Karte setzen, ganze Fahrpläne** (Gregs Wunsch, gleichzeitig mit iOS, `../docs/features/bus.md`). `HomeMapPicker`, `BusTimetables`,
  `BusPlan.timetable`, `ResortMap(area =)` für den ersten Ausschnitt. Noch nicht am Gerät.
- Testgerät: **Xiaomi Redmi Note 10 Pro, Android 13 (API 33)**. Google Play-Dienste wären erlaubt, werden aber
  bisher nicht gebraucht (Auto-Start läuft über `LocationManager.addProximityAlert`).

## Technik

| Punkt | Wert |
|---|---|
| Sprache / UI | Kotlin, Jetpack Compose (Material 3, Farben aus `designsystem/Theme.kt`) |
| Build | Gradle 9.9 (Wrapper), Android Gradle Plugin 9.5 (eingebautes Kotlin), Kotlin 2.5, Versionen in `gradle/libs.versions.toml` |
| SDK | `minSdk` 29 (Android 10), `targetSdk` 36, `compileSdk` 37.2 (Compose BOM 2026.12 verlangt das) |
| Bibliotheken | AndroidX/Compose, MapLibre Native Android, kotlinx-serialization, Coroutines |
| ABIs | arm64-v8a (Handy) und x86_64 (Emulator), hält die APK kleiner |
| Paket-ID | `com.greg.skitracker` – **nie ändern** (sonst neue App, Daten weg) |
| Module | `:core` = Logik ohne Android (Gegenstück zu `ios/Skitracker/Core`), `:app` = alles mit Android |

Bauen und testen (aus `android/`):
```bash
./gradlew :core:test          # Logik-Tests, laufen überall ohne Android-SDK
./gradlew :app:assembleRelease  # APK -> app/build/outputs/apk/release/app-release.apk (braucht Android-SDK)
```
Android-SDK in der Cloud: `sdkmanager "platforms;android-37.2" "build-tools;36.0.0" platform-tools` nach
`/opt/android-sdk`, dann `ANDROID_HOME=/opt/android-sdk` oder `sdk.dir` in `local.properties` (nicht eingecheckt).
Braucht Netzzugriff auf `dl.google.com`.

Android Studio: Ordner `android/` öffnen (nicht den Hauptordner). Handy per USB mit Entwickleroptionen und
USB-Debugging (bei Xiaomi zusätzlich „Über USB installieren“ einschalten), dann ▶ Run.

Bilder, Skigebiets-Daten, Karten (PMTiles), Schriften und Replays kommen direkt aus `../ios/Skitracker/Resources`
(`assets.srcDirs` in `app/build.gradle.kts`). Nicht kopieren.

## Architektur (spiegelt iOS)

```
core/   com.greg.skitracker.core.*   domain, geo, sensors (Schnittstellen), tracking, analysis, matching, power,
                                     safety, weather, resort, replay, backup, store (DayStore), session
                                     (TrackingSession), map (MapStyle)
app/    com.greg.skitracker.app            Einstieg (SkitrackerApp/AppContainer), MainActivity, Navigation, AppVersion
        com.greg.skitracker.features.*     Compose-Bildschirme (today, mountain, season, history, …), kennen sich nicht
        com.greg.skitracker.services       Vordergrunddienst, Mitteilungen, Auto-Start
        com.greg.skitracker.infrastructure live Sensoren, Assets, Einstellungen, Wetter
        com.greg.skitracker.designsystem   Farben, Abstände, Bausteine, Format
```

- `AppContainer` (in `SkitrackerApp.kt`) steckt alles zusammen; Bildschirme holen es mit `context.container`.
- `TrackingSession` in `:core` enthält die ganze Aufzeichnungs-Logik (testbar mit Replays); der
  `TrackingForegroundService` hält nur den Prozess am Leben und zeigt die Mitteilung.
- Speicher: `DayStore` mit Dateien je Tag (`store/days/<ID>/day.json`, `chunk-*.bin` im iOS-Trackpunkt-Format,
  `segments.json`, `engine.json`). Kein Room.
- Einstellungen: `SettingsStore` (SharedPreferences, je Gruppe ein JSON wie die UserDefaults-Schlüssel auf iOS).

## Entsprechungen iOS → Android

| iOS | Android |
|---|---|
| SwiftUI, `@Observable` | Compose, `StateFlow` (`collectAsState`) |
| SwiftData | `DayStore` (Dateien, Trackpunkte als Binärblöcke wie auf iOS) |
| CoreLocation, Hintergrund-Standort | `LocationManager` (GPS-Provider) im Vordergrunddienst |
| `CMAltimeter` (Barometer) | `Sensor.TYPE_PRESSURE` (nicht jedes Gerät hat eins → Fallback GPS-Höhe) |
| `CMMotionActivity` | entfällt (keine Aktivitäts-Ereignisse; Erkennung kommt ohne aus) |
| `CMMotionManager` | `SensorManager` (Beschleunigung, Gyroskop, Schwerkraft) |
| MapLibre Native iOS | MapLibre Native Android (gleicher Kartenstil, gleiche PMTiles) |
| Swift Charts | Compose `Canvas` |
| App Intents / Siri | App Shortcuts (`shortcuts.xml`) |
| `CLMonitor` (Auto-Start) | `LocationManager.addProximityAlert` → Mitteilung „Skitag starten?“ |
| Signatur-Ablauf (7 Tage) | entfällt (APK läuft unbegrenzt) |

## Rahmenbedingungen

- Wie iOS: **komplett offline**, Akku zuerst, Daten nur lokal, Tracking startet von Hand. Einzige Ausnahme: Mit Freunden
  (Gregs Wunsch 22.12.2026) schickt die App die Position verschlüsselt an den eigenen Server, `../docs/features/live-crew.md`.
- Externe Bibliotheken außer AndroidX/Compose und MapLibre **nur nach Rückfrage bei Greg** (insbesondere Google
  Play-Dienste).
- **Signaturschlüssel**: Updates einer installierten APK gehen nur mit demselben Schlüssel. Der Schlüssel liegt nie
  im Repo (`*.jks`, `*.keystore` sind ignoriert). Vor der ersten Installation mit Greg klären, auf welchem Rechner
  gebaut wird.
- **Versionsnummer bei jedem Commit unter `android/` anpassen**: `app/AppVersion.kt` und `versionCode`/`versionName`
  in `app/build.gradle.kts`. Seit 31.12.2026 **gemeinsam mit iOS gezählt**: `NUMBER` und `BUILD` = höchste Nummer
  **beider** Apps + 1 (auch in `../ios/Skitracker/App/AppVersion.swift` nachsehen), `PATCH` bleibt 0; `versionCode` = BUILD × 100.
  Einzelheiten: `../SYNC.md` → „Versionsnummern“.

## Offene Fragen an Greg

- Signaturschlüssel: Die Alltags-APK kommt seit 29.12.2026 vom Windows-Laptop und liegt in den GitHub-Releases
  (`../docs/features/app-update.md`). Sie trägt den Debug-Schlüssel dieses Laptops (seit 143.14 als Release-Build). Ein eigener Release-Schlüssel
  ginge nur mit Deinstallieren (vorher Backup).
