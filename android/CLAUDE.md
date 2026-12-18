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

- 18.12.2026: **Grundgerüst** (Version 0.1, Build 1). Gradle-Projekt mit `:core` (reines Kotlin, JVM-Tests) und
  `:app` (Compose, drei Tabs Heute/Berg/Saison als Platzhalter, Farben „Pulverschnee“ aus iOS übernommen).
  Noch keine Funktion portiert. Nächster Schritt: erster großer Sync iOS → Android (siehe `../SYNC.md`).

## Technik

| Punkt | Wert |
|---|---|
| Sprache / UI | Kotlin, Jetpack Compose (Material 3, Farben aus `designsystem/Theme.kt`) |
| Build | Gradle 9.9 (Wrapper), Android Gradle Plugin 9.5 (eingebautes Kotlin), Kotlin 2.5, Versionen in `gradle/libs.versions.toml` |
| SDK | `minSdk` 29 (Android 10), `compileSdk`/`targetSdk` 36 |
| Paket-ID | `com.greg.skitracker` – **nie ändern** (sonst neue App, Daten weg) |
| Module | `:core` = Logik ohne Android (Gegenstück zu `ios/Skitracker/Core`), `:app` = alles mit Android |

Bauen und testen (aus `android/`):
```bash
./gradlew :core:test          # Logik-Tests, laufen überall ohne Android-SDK
./gradlew :app:assembleDebug  # APK -> app/build/outputs/apk/debug/app-debug.apk (braucht Android-SDK)
```
Android Studio: Ordner `android/` öffnen (nicht den Hauptordner).

## Architektur (spiegelt iOS)

```
core/   com.greg.skitracker.core.*   domain, geo, sensors (Schnittstellen), tracking, analysis, matching, power, safety
app/    com.greg.skitracker.app            Einstieg, AppTab, AppVersion
        com.greg.skitracker.features.*     Compose-Bildschirme (today, mountain, season, …), kennen sich nicht
        com.greg.skitracker.services       Zustand für die UI (StateFlow), TrackingService
        com.greg.skitracker.infrastructure live Sensoren, Replay, Room, MapLibre, Backup
        com.greg.skitracker.designsystem   Farben, Abstände, Bausteine
```

Harte Regeln (wie auf iOS):
1. `:core` hängt von **nichts** aus Android ab (das erzwingt das Modul). Eigene Typen (`GeoPoint`, `TrackSample` …)
   statt `android.location.Location`.
2. Sensoren nur über eine `SensorSource`-Schnittstelle (`Flow<SensorEvent>`) und einen `SensorHub`; Live- und
   Replay-Quellen liefern dieselben Ereignisse. Replays (`.skireplay`) aus `ios/Skitracker/Resources/Replays/`
   sind die gemeinsamen Test-Daten: Ergebnisse müssen auf beiden Plattformen gleich sein.
3. Tracking läuft unabhängig von der UI in einem **Vordergrunddienst** (`foregroundServiceType="location"`),
   UI-Werte gedrosselt (höchstens ~10×/s).
4. Alle Schwellwerte in `TrackingTuning` (Werte aus iOS übernehmen).
5. Datei-Formate (Backup, Replay) bitgenau wie iOS, siehe `../docs/formats.md`. Ein Backup vom iPhone muss sich
   auf Android einlesen lassen und umgekehrt.
6. Neue Logik in `:core` immer mit Tests.

## Entsprechungen iOS → Android (Vorschlag für die Portierung)

| iOS | Android |
|---|---|
| SwiftUI, `@Observable` | Compose, `ViewModel` + `StateFlow` |
| SwiftData | Room (Trackpunkte als Binärblöcke wie auf iOS) |
| CoreLocation, Hintergrund-Standort | `LocationManager` (GPS-Provider) im Vordergrunddienst |
| `CMAltimeter` (Barometer) | `Sensor.TYPE_PRESSURE` (nicht jedes Gerät hat eins → Fallback GPS-Höhe) |
| `CMMotionActivity` | Activity Recognition (braucht Google Play-Dienste, erst nach Rückfrage) oder eigene Erkennung aus Beschleunigung |
| `CMMotionManager` | `SensorManager` (Beschleunigung, Gyroskop, Schwerkraft) |
| MapLibre Native iOS | MapLibre Native Android (gleicher Kartenstil, gleiche PMTiles) |
| Swift Charts | Compose `Canvas` |
| App Intents / Siri | App Shortcuts (`shortcuts.xml`) und Schnellstart-Kachel |
| `CLMonitor` (Auto-Start) | Geofencing (Play-Dienste) oder eigener Check per Standort-Abfrage |
| Signatur-Ablauf (7 Tage) | entfällt (APK läuft unbegrenzt) |

## Rahmenbedingungen

- Wie iOS: **komplett offline**, Akku zuerst, Daten nur lokal, Tracking startet von Hand.
- Externe Bibliotheken außer AndroidX/Compose und MapLibre **nur nach Rückfrage bei Greg** (insbesondere Google
  Play-Dienste).
- **Signaturschlüssel**: Updates einer installierten APK gehen nur mit demselben Schlüssel. Der Schlüssel liegt nie
  im Repo (`*.jks`, `*.keystore` sind ignoriert). Vor der ersten Installation mit Greg klären, auf welchem Rechner
  gebaut wird.
- **Versionsnummer bei jedem Commit unter `android/` erhöhen**: `app/AppVersion.kt` und `versionCode`/`versionName`
  in `app/build.gradle.kts`.

## Offene Fragen an Greg

- Welches Android-Handy (Modell, Android-Version)? Hat es ein Barometer?
- Wo wird gebaut und installiert (Android Studio auf dem Mac oder Windows, APK per Kabel)?
- Dürfen Google Play-Dienste genutzt werden (bessere Aktivitäts-Erkennung, Geofencing)?
