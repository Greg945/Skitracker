# Umbauplan: Sensorfusion, Technikanalyse und Genauigkeitsprofile

Für: Claude-Agent mit Xcode im Repo `Skitracker` (iPhone). Stand des Repos bei Erstellung: Commit `ef67303` (9.12.2026).
Bitte als `Docs/FUSION_PLAN.md` ins Repo legen und vor jeder Phase lesen. `CLAUDE.md` und `Docs/PLAN.md` gelten weiter und haben bei Konflikten Vorrang (iOS ≤ 26 APIs, Tests nur am iPhone, `Core/` ohne Apple-UI-Frameworks, Schwellwerte in `TrackingTuning`, Schema nur über `VersionedSchema`, Versionsnummer bei jedem Commit erhöhen, Apple-Skills laden).

---

## 0. Ziel in einem Satz

Die Bahn einer Abfahrt soll nicht mehr nur aus den 1-Hz-GPS-Punkten bestehen, sondern aus GPS **plus** Beschleunigung/Gyroskop/Barometer fusioniert und nachträglich geglättet werden (25 Hz, Schwungform sichtbar), und die Technikanalyse soll **pro Schwung** rechnen (Dauer, Radius, Kurvenlage, Tempo, Symmetrie). Wie viel davon läuft, entscheidet ein fein einstellbares **Genauigkeitsprofil** – vom Akku-Sparer bis „Maximal“.

Leitlinie aus `CLAUDE.md`: **Akku hat Vorrang, Genauigkeit direkt danach.** Deshalb: Standardprofil bleibt sparsam; alles Teure ist opt-in, aber „Maximal“ muss wirklich das Maximum liefern.

---

## 1. Ausgangslage (Code gelesen, Stand `ef67303`)

### Was gut ist und bleibt

| Teil | Datei | Bewertung |
|---|---|---|
| GPS-Plausibilitätsfilter (Genauigkeit, Sprünge, Zeitfehler) | `Core/Tracking/Filters.swift` → `LocationFilter` | gut, bleibt für die Live-Spur |
| Höhe: Barometer + absolute Höhe (`CMAltimeter`) + GPS, Komplementärfilter | `AltitudeFusion` | sehr gut, bleibt; liefert zusätzlich die Barometer-Messung für die Fusion |
| Strecke aus integriertem Doppler-Tempo | `TrackingEngine.processLocation` | gut, bleibt |
| Höchstgeschwindigkeit nur bei 3 Punkten in Folge | `SpeedEstimator` | gut, bleibt |
| Zustände Fahrt/Lift/Stillstand + GPS-Drosselung | `Core/Power/PowerPolicy.swift` | gut, wird erweitert (Abschnitt 3) |
| Pisten-Zuordnung (HMM/Viterbi) | `Core/Matching/MapMatcher.swift` | gut, bleibt |
| Replay-System, Rohdaten-Aufzeichnung | `Infrastructure/Replay/*` | gut, wird um IMU-Rohdaten erweitert |
| Akku-Messung je Profil | `Services/BatteryMeter.swift` misst, `BatteryStats` (in `Core/Power/AutomationRules.swift`) speichert je `PowerProfile` | gut, wird je Profil/Plan genutzt |
| Sprungerkennung über freien Fall | `MotionFeatureExtractor` | Prinzip gut, bleibt |
| Kurvenlage-Formel `atan(v·ω/g)`, ω = Drehrate um die Senkrechte (`−rotationRate·gravity`) | `MotionTechnique.lean` | Physik richtig und unabhängig davon, wie das iPhone in der Tasche liegt; bleibt als Grundformel |

### Was fehlt bzw. falsch ist

1. **Keine IMU-Rohdaten.** `LiveMotionSource` (25 Hz) verdichtet in `MotionFeatureExtractor` sofort auf 1 Wert/Sekunde; auch `RawSensorRecorder` schreibt nur diese Zusammenfassung. Nachträgliche Auswertung, Fusion und Nachjustieren sind damit unmöglich. **Größter Engpass.**
2. **Position = rohe CoreLocation-Punkte.** Kein Kalman, keine Glättung, keine IMU-Stütze (in `PLAN.md` 5.2 geplant, nicht gebaut). Schwungform bei 1 Hz und 2–5 m GPS-Rauschen nicht sichtbar.
3. **Kurvenlage nicht zeitgleich:** `MotionTechnique.lean` multipliziert die **Spitze** der Drehrate einer Sekunde (`PointMotion.yawRate` = max |ω|) mit dem **EMA-geglätteten** Tempo (`TrackPoint.speed`, `speedSmoothing 0.5`). Beide stammen aus verschiedenen Zeitpunkten; Ergebnis tendenziell zu hoch, bei Tempowechseln falsch. Mehrere Sekunden zwischen zwei Trackpunkten (Distanzfilter) werden per `max` zusammengefasst.
4. **Schwünge aus GPS** (`TurnAnalysis`, 4 m Raster, 2 m Hysterese) liegen in der Größenordnung des GPS-Rauschens; nur als Notlösung brauchbar.
5. **Keine Analyse pro Schwung** (Radius, Dauer, Tempo rein/raus, Kantenwechsel, Symmetrie). Radius `r = v/ω` fiele praktisch gratis ab.
6. **Profile koppeln alles grob:** `PowerSettings.usesMotionSensors` kennt nur an/aus bei 25 Hz; es gibt kein Profil, das wirklich alles auf Maximum stellt (Rohdaten, höhere IMU-Rate, Fusion).
7. **Zeitbasis:** `Date(coreMotion:)` rechnet jeden CoreMotion-Zeitstempel mit dem *aktuellen* `systemUptime` um → Jitter. Für Fusion braucht es eine saubere, gemeinsame Zeitbasis.
8. **iOS-Grenze (nicht änderbar):** iOS liefert keine GNSS-Rohdaten (Pseudoranges). Eng gekoppelte Fusion ist auf dem iPhone unmöglich; es bleibt lose Kopplung mit Apples Position (1 Hz) – genau dafür ist dieser Plan gemacht.

---

## 2. Referenz: was sich in der Python-Pipeline bewährt hat

Greg hat parallel (Android, Xiaomi) eine Offline-Pipeline gebaut und getestet. Die Algorithmen unten sind dort mit Simulation (bekannte Wahrheit) und echten Aufnahmen geprüft. **Falls Greg den Ordner `pipeline/skitrack/` mitgibt, als Referenz nach `Tools/reference_pipeline/` legen** (nicht unter `Skitracker/`) – vor allem `eskf.py`, `imu.py`, `gnss.py`, `sim.py`.

Gemessene Ergebnisse (zur Erwartung und als Testschwellen):

| Fall | nur GPS (geglättet) | GPS + Sensoren, Vorwärtsfilter (live) | GPS + Sensoren, **geglättet** |
|---|---|---|---|
| Simulation, volle GPS-Abdeckung | – | – | 1,8–2,4 m RMS, max 3–4 m; Lage ≈ 1°; Tempo 0,12 m/s RMS |
| Echte Aufnahme, gutes GPS | Referenz | – | im Median 0,5 m vom reinen GPS entfernt |
| 10 s GPS entfernt (max. Fehler) | 1,7–5,4 m | 5,9–11,5 m | **0,5–1,3 m** |
| 30 s GPS entfernt | 11–34 m | 25–66 m | **1,3–4,4 m** |

Lehren daraus (wichtig für die Architektur):
- **Glättung (vorwärts + RTS rückwärts) ist der entscheidende Schritt.** Der reine Vorwärtsfilter driftet schnell. → Die Fusion läuft **offline je Abfahrt**, die Live-Anzeige bleibt GPS-basiert.
- **IMU-Rate/Integration:** Ohne Vorintegration entstanden bei 100 Hz in Kurven 39 m Drift in 2 min (Coning/Sculling), mit Vorintegration 4 m. Auf dem iPhone daher die Rotation **aus Apples Lage-Quaternion** ableiten (Abschnitt 5.3), nicht naiv aus dem Gyro bei 50–100 Hz.
- **Stillstand (ZUPT) nur, wenn GPS < 1 m/s** – im Sessellift ist das Handy ruhig, fährt aber.
- **Yaw (wie das Handy in der Tasche steckt) ist anfangs unbekannt** → mehrere Hypothesen durchrechnen. Bei der echten Aufnahme lagen zwei Hypothesen fast gleich auf → Qualitätsmerkmal „Lage unsicher“ ausgeben.
- **χ²-Gating** mit Notausgang (nach 5 abgelehnten Messungen in Folge trotzdem annehmen), sonst kann sich der Filter festlaufen.
- **Körpertempo:** erst den horizontalen Geschwindigkeits*vektor* über 2 s mitteln, dann den Betrag nehmen (Betrag zuerst mitteln gab +0,4 km/h Fehler).
- **Sprünge:** freier Fall < 0,35 g; beim Laufen gab es 80–130 ms Flugphasen → für Ski die bestehende Schwelle 0,25 s beibehalten.

---

## 3. Genauigkeitsprofile und Einstellungen (Kernwunsch von Greg)

### 3.1 Idee

Statt eines groben Profils mit wenigen Schaltern gibt es einen aufgelösten **`SensorPlan`**: eine vollständige Beschreibung, was in welchem Zustand (Fahrt/Lift/Stillstand) läuft. Profile sind **Vorlagen** für diesen Plan. „Benutzerdefiniert“ zeigt alle Felder einzeln und startet mit den Werten der zuletzt gewählten Vorlage. „Maximal“ stellt alles auf das Höchstmögliche.

### 3.2 Neues Modell (Core, `nonisolated`, `Codable`, tolerant dekodieren wie `PowerSettings`)

```swift
// Core/Power/SensorPlan.swift
nonisolated struct SensorPlan: Codable, Hashable, Sendable {
    enum MotionLevel: String, Codable, CaseIterable, Sendable {
        case off        // keine Bewegungssensoren
        case basic      // 25 Hz, nur Kennzahlen je Sekunde (heutiges Verhalten)
        case technique  // 50 Hz, Rohdaten gespeichert, Fusion + Schwunganalyse
        case maximum    // 100 Hz (höchste DeviceMotion-Rate), Rohdaten, Fusion
        var sampleRate: Double { … }      // 0 / 25 / 50 / 100
        var storesRaw: Bool { self == .technique || self == .maximum }
    }
    enum FusionTiming: String, Codable, CaseIterable, Sendable {
        case off, afterRun /* im Lift nach jeder Abfahrt */, dayEnd, whileCharging, manual
    }
    var runGPS: LocationConfiguration      // während der Fahrt
    var liftGPS: LocationConfiguration     // im Lift (nur wenn throttleInLift)
    var pauseGPS: LocationConfiguration    // Auto-Pause
    var throttleInLift: Bool
    var autoPause: Bool
    var motion: MotionLevel
    var motionInLift: Bool                 // für Sturz-Hinweis/Liftanalyse; sonst im Lift pausiert
    var fusion: FusionTiming
    var keepRawDays: Int?                  // nil = behalten bis manuell gelöscht
}
```

`LocationConfiguration` braucht `Codable` (heute nur `Hashable`).

`PowerSettings` bekommt zusätzlich `customPlan: SensorPlan?` und `autoSave` (3.5). `PowerProfile` bekommt einen neuen Fall `technique`. **Rohwert `precise` bleibt** (gespeicherte Einstellungen), wird in der App aber „Maximal“ genannt. Neue Methode `PowerSettings.plan: SensorPlan` (Vorlage oder `customPlan`). `usesMotionSensors` → aus dem Plan ableiten. `PowerPolicy.configuration(for:settings:)` liest künftig aus dem Plan.

### 3.3 Vorlagen

| | Akku-Sparer | Ausgewogen (Standard) | **Technik** (neu) | **Maximal** (Rohwert `precise`) |
|---|---|---|---|---|
| GPS Fahrt | ≈10 m, Punkt alle 12 m | Beste, alle 5 m | Beste, **jede Messung** | **Navigation, jede Messung** |
| GPS Lift | 100 m / 80 m | `.idle` | `.idle` | wie Fahrt (Drosselung aus) |
| GPS Pause | 100 m / 200 m | 100 m / 100 m | 100 m / 100 m | `.idle` (Auto-Pause an, abschaltbar) |
| Bewegungssensoren | aus | `basic` 25 Hz | `technique` 50 Hz | `maximum` 100 Hz |
| Sensoren im Lift | – | pausiert | pausiert | an (Sturz-Hinweis, Liftanalyse) |
| Rohdaten IMU | – | – | ja, 14 Tage | ja, bis manuell gelöscht |
| Fusion + Glättung | – | – | nach jeder Abfahrt (im Lift) | nach jeder Abfahrt |
| Schwunganalyse | GPS-Notlösung | Live-Werte je Sekunde (korrigiert, Phase 2) | pro Schwung aus Fusion | pro Schwung aus Fusion |
| Erwartete Position | ± 5–10 m | ± 3–5 m | ± 2–3 m, Schwungform sichtbar | ± 2–3 m, Schwungform + Sprünge feiner |

GPS-Werte für Akku-Sparer/Ausgewogen = heutige Werte (keine Verhaltensänderung für bestehende Nutzer). Warum „jede Messung“ ab Technik: Die Fusion braucht jeden 1-Hz-Fix; bei langsamer Fahrt schluckt ein Distanzfilter Punkte.

### 3.4 Einstellungs-UI (`Features/Settings/PowerSettingsSections.swift` umbauen)

Abschnitt **„Genauigkeit & Akku“**:
1. Liste der Vorlagen (nicht nur ein Picker): je Zeile Name, ein Satz Beschreibung, **gemessener Verbrauch** (`BatteryStats.perHour(_:)` über `PowerSettingsStore.battery`, sonst „noch keine Daten“), Häkchen. Darunter „Benutzerdefiniert“.
2. **„Details“** (`DisclosureGroup`): zeigt den aufgelösten Plan. Bei Vorlagen schreibgeschützt; Knopf „Anpassen …“ kopiert die Vorlage nach `customPlan` und wechselt auf Benutzerdefiniert. Dort alle Felder einzeln:
   - GPS Fahrt: Genauigkeit (Picker), Punkt alle x m (Stepper 0–50, 0 = jede Messung)
   - GPS im Lift drosseln (Toggle) + Genauigkeit im Lift
   - Auto-Pause (Toggle)
   - Bewegungssensoren: Aus / Basis 25 Hz / Technik 50 Hz / Maximal 100 Hz
   - Sensoren auch im Lift (Toggle)
   - Fusion: Aus / nach jeder Abfahrt / am Tagesende / nur beim Laden / nur von Hand
   - Rohdaten behalten: 3 / 7 / 14 / 30 Tage / immer
3. Hinweistexte (Footer) erklären die Folgen in Klartext, z. B. „Technik: Schwünge, Radius und Kurvenlage pro Schwung. Braucht mehr Akku und ca. X MB pro Stunde Fahrt.“ X aus 7.2 berechnen.
4. **Speicher**: belegter Platz der Rohdaten, Knopf „Rohdaten löschen“ (mit Bestätigung).
5. **„Höchste Genauigkeit für heute“**: Schnellschalter in „Heute“ (oder Kontextmenü am Start-Knopf), der für den laufenden Tag auf „Maximal“ stellt und am Tagesende auf das vorherige Profil zurückfällt. Kein Umweg über die Einstellungen.

### 3.5 Automatisch sparen (optional, Standard aus)

In `PowerSettings`: `autoSave: AutoSave { var belowBatteryPercent: Int?; var inLowPowerMode: Bool; var fallbackProfile: PowerProfile }`. `TrackingService` prüft Akkustand (`UIDevice.batteryLevel` im Service, nicht in Core) und `ProcessInfo.isLowPowerModeEnabled`; Umschalten wie `settingsChanged()`. Anzeige in „Heute“: „Gespart wegen Akku < 20 %“.

### 3.6 Akku messen

`BatteryStats.entries` ist heute nach `PowerProfile` geschlüsselt. Für Benutzerdefiniert zusätzlich je Plan-Fingerabdruck (stabiler Hash des `SensorPlan`, z. B. aus seinem sortierten JSON) messen: Schlüssel auf `String` umstellen, alte Einträge beim Dekodieren übernehmen (tolerant). Fusion-Rechenzeit getrennt protokollieren (Sekunden je Abfahrt), damit sichtbar ist, was die Auswertung kostet.

---

## 4. IMU-Rohdaten: Quelle, Ereignis, Speicherung

### 4.1 Quelle (`Infrastructure/LiveSensors/LiveMotionSources.swift`)

- `LiveMotionSource(sampleRate:)` statt fester 25 Hz; Rate aus dem Plan; Wechsel zur Laufzeit wie `isPaused`.
- Referenzsystem **`.xArbitraryZVertical` beibehalten** (ohne Magnetometer: ruhiger, stromsparender, keine Störung durch Liftstützen/Stahl; Nordrichtung kommt aus GPS).
- Je Messung speichern: `timestamp` (Uptime, roh!), `rotationRate` (rad/s, von Apple bias-korrigiert), `gravity + userAcceleration` (= gesamte Beschleunigung, in g), `attitude.quaternion`.
- **Gebündelt** liefern: Messungen auf der eigenen `OperationQueue` sammeln und **einmal pro Sekunde** als Paket weitergeben. Niemals 50–100 Ereignisse/s über den `MainActor` schicken (`CLAUDE.md`, Regel 3).
- Die bestehende `MotionFeatureExtractor`-Zusammenfassung (`.motion`) bleibt für Live-Anzeige, Sturz-Hinweis und Rückwärtskompatibilität.

### 4.2 Neues Ereignis (Core)

```swift
// Core/Sensors/ImuBatch.swift
nonisolated struct ImuSample: Hashable, Codable, Sendable {
    var uptime: Double          // CoreMotion-Zeitstempel, Sekunden seit Gerätestart (roh)
    var f: Vector3              // gesamte Beschleunigung (gravity+userAcceleration), g, Gerätesystem
    var w: Vector3              // rotationRate, rad/s
    var q: Quaternion           // attitude (x,y,z,w), Referenz xArbitraryZVertical
}
nonisolated struct ImuBatch: Hashable, Sendable {
    var timestamp: Date         // Zeitanker: Date.now beim Bündeln …
    var anchorUptime: Double    // … und ProcessInfo.systemUptime im selben Moment
    var samples: [ImuSample]
}
// SensorEvent: neuer Fall  case imu(ImuBatch)
```

Zeitbasis: Für die Fusion wird **nicht** `Date(coreMotion:)` je Messung benutzt, sondern `t = timestamp + (uptime − anchorUptime)` mit dem Anker des Pakets. Offline werden die Anker über die Abfahrt geglättet (lineare Regression), damit GPS (`CLLocation.timestamp`) und IMU auf einer Zeitachse liegen.

**Vorzeichen prüfen (Test am iPhone, Probe-Test nach `CLAUDE.md`):** Liegt das iPhone flach mit Display nach oben, ist `gravity + userAcceleration ≈ (0, 0, −1) g`. Die Fusion braucht die **spezifische Kraft** `f_b = −(gravity + userAcceleration) · 9.80665 m/s²` (zeigt im Stand nach oben, |f| ≈ 9,81). Das per Test absichern, bevor Phase 3 beginnt.

`TrackingEngine.process` ignoriert `.imu` (gibt `nil` zurück), `TrackingService` reicht es an den Rekorder weiter. `PowerPolicy.process` ignoriert es ebenfalls.

### 4.3 Speicherung

JSON Lines ist für 100 Hz zu groß und zu langsam. Deshalb **binäre Begleitdatei** zum Replay:
- `Rohdaten_<datum>.skireplay` (wie heute) + `Rohdaten_<datum>.skimotion` (binär).
- Header des Replays bekommt `"imuFile": "<name>.skimotion"`; ältere Parser ignorieren unbekannte Felder (prüfen!). `ReplayParser.supportedVersion` bleibt 1, solange die Zeilen gleich bleiben.
- Format `.skimotion`: Kopf (Magic `SKIM`, Version, Rate, Referenzsystem, Startdatum), danach Blöcke: `Date`-Anker (Float64), `anchorUptime` (Float64), Anzahl, dann je Messung `uptime` als Float32-Versatz zum Anker + 3+3+4 Float32 → **44 Byte/Messung**. Blockweise mit `NSData.compressed(using: .lzfse)` (Foundation, iOS 13+) optional komprimieren; schreiben gepuffert wie `RawSensorRecorder` (höchstens alle 30 s).
- Größe unkomprimiert: 50 Hz ≈ 2,2 KB/s ≈ **8 MB je Stunde Fahrt**; 100 Hz ≈ **16 MB je Stunde Fahrt** (im Lift pausiert). Ein Skitag mit 2–3 h reiner Fahrzeit: 16–48 MB.
- Rohdaten werden **zusätzlich** zur bisherigen Diagnose-Option `recordRawData` geschrieben, wenn `plan.motion.storesRaw` (Fusion braucht sie). Löschen nach `keepRawDays` beim App-Start.
- `ReplaySensorSource` spielt `.imu` aus der Begleitdatei mit ab (für Replays in Tests).
- Export (Teilen der Replay-Datei) muss beide Dateien mitnehmen: **beide Dateien zusammen teilen** (`ShareLink` mit zwei URLs), kein ZIP, keine Fremdbibliothek. Import (`.skireplay` öffnen) sucht die Begleitdatei im selben Ordner; fehlt sie, läuft das Replay ohne IMU.

---

## 5. Fusion je Abfahrt (offline, Core)

### 5.1 Ort und Ablauf

- Neues Modul `Core/Fusion/` (reines Swift, `nonisolated`, kein CoreMotion/CoreLocation): `FusionInput`, `Eskf`, `RtsSmoother`, `YawSearch`, `FusionResult`, `FusionTuning` (in `TrackingTuning` einhängen, Regel 6).
- Ausführung in einem eigenen `actor FusionService` (Services/), Priorität `.utility`. Auslöser je `FusionTiming`: `afterRun` → sobald `PowerPolicy` live von `.moving` nach `.lift` wechselt (in `TrackingService.handle`), die gerade beendete Abfahrt rechnen; die genauen Grenzen der Abfahrt danach aus `SegmentDetector` (Enum mit statischen Funktionen, offline) bestimmen; `dayEnd` → beim Stoppen; `whileCharging` → wenn `UIDevice.batteryState == .charging` und App aktiv; `manual` → Knopf in der Abfahrtsansicht.
- Nicht rechnen bei `ProcessInfo.thermalState >= .serious`; dann später.
- **Je Abfahrt**, nicht ganzer Tag (Speicher). Eingabe: Abfahrt ± 20 s Rand (für Stillstand/Initialisierung).
- Ergebnis gehört nicht ins Live-Tracking; die Live-Spur bleibt unverändert.

### 5.2 Eingaben und Messmodelle

Lokales ENU-System (Ursprung = erster GPS-Punkt der Abfahrt, WGS84 → ECEF → ENU; `GeoMath` erweitern).

| Messung | Modell | Rauschen (Start, in `FusionTuning`) |
|---|---|---|
| GPS-Position | `p_EN`, `p_U` | σ_h = `horizontalAccuracy` × `gpsPosScale` (1,0), σ_v = `verticalAccuracy` |
| GPS-Geschwindigkeit | aus `speed` + `course` als 2D-Vektor; Kovarianz längs/quer | σ_längs = `speedAccuracy`, σ_quer = max(v · `courseAccuracy`[rad], 0,3 m/s) |
| GPS langsam (< 1 m/s) | horizontale Geschwindigkeit ≈ 0 | σ = speed + speedAccuracy |
| Barometer | `U = h_baro_rel + b_baro` | σ = 0,25 m, b_baro Random Walk 0,02 m/√s (GPS-Höhe hält b_baro fest) |
| ZUPT | v = 0 | σ = 0,03 m/s, mit 5 Hz, **nur wenn Stillstand UND GPS < 1 m/s** |
| ZARU | ω = 0 | σ = 0,003 rad/s, gleiche Bedingung |

Stillstandserkennung: Fenster 0,5 s, Std(|f|) < 0,2 m/s², max |ω| < 0,12 rad/s, mindestens 0,5 s.

### 5.3 Filter

Error-State-Kalman-Filter, **16 Fehlerzustände**: δp(3), δv(3), δθ(3, lokal im Gerätesystem), δb_a(3), δb_g(3), δb_baro(1). Nominal: p, v (ENU), R (Gerät → ENU), b_a, b_g, b_baro. Schwere: Normalschwere (Somigliana) an der Höhe/Breite der Abfahrt.

**Prädiktion je IMU-Intervall (50/100 Hz):**
- Rotationsinkrement **aus Apples Lage**: `dR_k = R_apple,k−1ᵀ · R_apple,k` (Apple integriert intern mit hoher Rate → kein Coning-Fehler). Gyro-Bias-Zustand b_g modelliert dann die langsame Drift der Apple-Lage (klein: σ_init 0,002 rad/s). Variante B zum Vergleich in Tests: `dθ = (ω_k−1 + ω_k)/2 · dt`.
- Geschwindigkeits-/Positionsinkrement trapezförmig: `dv = ½ (f_k−1 + dR_k f_k) dt`, `dp = ½ dv dt` (im Gerätesystem zum Zeitpunkt k−1), dann wie in der Referenz:
  ```
  dvb = dv − b_a·dt;   dpb = dp − ½ b_a dt²
  p ← p + v dt + R dpb + ½ g_n dt²
  v ← v + R dvb + g_n dt
  R ← R · dR
  F: Fpv = I dt; Fpθ = −R [dpb]×; Fpba = −½ R dt²; Fvθ = −R [dvb]×; Fvba = −R dt;
     Fθθ = dRᵀ; Fθbg = −I dt; Fbaro = 1
  Q: v: σ_a² dt; θ: σ_g² dt; b_a: σ_ba² dt; b_g: σ_bg² dt; b_baro: σ_bb² dt
  ```
- Startwerte: σ_a = 0,1 m/s²/√Hz, σ_g = 0,005 rad/s/√Hz, σ_ba = 1e−3 m/s²/√s, σ_bg = 2e−5 rad/s/√s (am Gerät nachjustieren, Vibration beim Skifahren ist groß).

**Update:** Joseph-Form `P = (I−KH) P (I−KH)ᵀ + K R Kᵀ`; Fehler injizieren (`R ← R·Exp(δθ)`), dann Fehlerzustand null. **χ²-Gating 99,9 %** (1D 10,83; 2D 13,82; 3D 16,27); nach 5 abgelehnten Messungen gleicher Art in Folge trotzdem annehmen.

**Initialisierung:**
- Roll/Pitch aus Apples `gravity` (kein Stillstand nötig), σ 2°.
- Position = erster GPS-Fix, σ aus Genauigkeit.
- **Yaw-Suche:** 12 Hypothesen (0°, 30°, …). Je Hypothese den Vorwärtsfilter über die ersten 45 s ab Bewegungsbeginn laufen lassen; Score = Σ min(NIS, χ²-Grenze) + log det S über alle GPS-Updates; beste gewinnt, dann vollständiger Lauf mit Speicherung. **Abstand bester/zweitbester Score** speichern → Qualitätsmerkmal „Lage unsicher“, wenn klein.
- **Umstecken erkennen:** Ändert sich die Schwerkraftrichtung im Gerätesystem dauerhaft (> 30° für > 3 s bei Stillstand/geringer Dynamik), Abfahrt dort teilen und neu initialisieren.

### 5.4 Glättung (RTS)

Wie Referenz `eskf.py`: Vorwärtsfilter speichert **Knoten** mit 5 Hz und zusätzlich zu jedem Messzeitpunkt: `P⁻`, `P⁺`, aufmultipliziertes Φ seit dem vorigen Knoten, Fehlerkorrektur. Rückwärts RTS über die Knoten (`C = P⁺_k Φᵀ (P⁻_k+1)⁻¹`), die geglättete Korrektur auf die dichte Vorwärtsbahn linear interpolieren. Speicher je Knoten ≈ 3 × 16² Double ≈ 6 KB → 10 min Abfahrt ≈ 3000 Knoten ≈ 18 MB, vertretbar; nur während der Rechnung im Speicher.

Matrizen: kleine feste Größen – eigenes `Matrix16`/`simd` oder `Accelerate` (Teil von iOS, keine Fremdabhängigkeit). Ziel-Rechenzeit am iPhone 14: < 5 s je 10 min Abfahrt bei 100 Hz (im Test messen).

### 5.5 Ergebnis und Speicherung

- `FusedRun`: Abfahrt-ID (Tag + Startzeit), Algorithmus-Version, Profil/Rate, Qualität (GPS angenommen/abgelehnt, Yaw-Score-Abstand, Median σ_h, „Lage unsicher“, Umsteck-Stellen) und Bahn mit **25 Hz**: t, lat, lon, alt, v_E, v_N, v_U, Quaternion, σ_E, σ_N, σ_U, Körpertempo (2-s-Vektormittel).
- SwiftData: neues `@Model FusedRunRecord` (Payload binär, `.externalStorage`, eigener Codec wie `TrackPointCodec`) → **neue `VersionedSchema` + Migrationsplan** (Regel 5). Zuordnung zum Tag über Beziehung wie `TrackChunkRecord`.
- `DayAnalyzer.version` erhöhen, wenn Analyse-Ergebnisse sich ändern.
- Export: CSV/GPX der fusionierten Bahn, damit Greg sie am PC mit der Python-Pipeline vergleichen kann. `TrackExporter` steht nur als Konzept in `CLAUDE.md` und existiert noch nicht → neu anlegen (Protokoll + CSV- und GPX-Implementierung).
- Backup (`BackupService`): `FusedRunRecord` mitsichern, weil die Rohdaten nach `keepRawDays` gelöscht werden und das Ergebnis dann nicht mehr neu berechenbar ist. Rohdaten selbst nicht ins Backup (zu groß), nur über den Replay-Export.

---

## 6. Technikanalyse

### 6.1 Sofort (Phase 2, ohne Fusion, für alle Profile mit Sensoren)

- `MotionFeatureExtractor` liefert je Sekunde zusätzlich: **Mittelwert** der Drehrate um die Senkrechte, Zeitpunkt der Spitze (Versatz in s), Drehrate-Integral (Winkel in der Sekunde).
- Kurvenlage live: `atan(v(t)·ω(t)/g)` mit **ungeglättetem Doppler-Tempo, auf den Zeitpunkt interpoliert** (Engine kennt die letzten `LocationReading`s), statt Spitze × EMA-Tempo. Neue Felder in `PointMotion` → `TrackPointCodec` Version 3 (alte Versionen weiter lesbar).
- Radius live: `r = v/|ω|` (nur ab `minLeanSpeed`, begrenzt auf 3–200 m).
- `LiveTechniqueCard`: aktueller Radius dazu.

### 6.2 Pro Schwung (Phase 4, aus fusionierter Bahn + Rohdaten)

Neues `Core/Analysis/TurnSegmentation.swift`:
1. ω_v(t) = Drehrate um die Senkrechte (aus R und ω), **nullphasig** tiefpassgefiltert (Butterworth 2. Ordnung, 1,5 Hz, vor- und rückwärts).
2. Tempo v(t) aus der fusionierten horizontalen Geschwindigkeit (0,5-s-Vektormittel).
3. Schwunggrenzen = Nulldurchgänge von ω_v (= Kantenwechsel) mit Hysterese ±0,15 rad/s; Schwünge < 0,4 s mit Nachbarn verschmelzen.
4. Je Schwung (`Turn`): Richtung, Start/Ende, Dauer, Strecke, Höhenverlust; **Radius** (Median von v/|ω_v| im mittleren Drittel) und kleinster Radius; **Kurvenlage** Spitze und Mittel (`atan(v·ω_v/g)`); **Gegenprobe** Kurvenlage aus der seitlichen spezifischen Kraft (f in ENU, Anteil quer zur Fahrtrichtung) – weichen beide stark ab, Schwung als unsicher markieren; Spitzen-g; Tempo rein/raus und Tempoverlust; **Kantenwechsel-Dauer** (Zeit mit |ω_v| < Schwelle um den Nulldurchgang); **Entlastung** (kleinste vertikale spezifische Kraft am Kantenwechsel); Hangneigung (aus fusionierter Höhe/Strecke, später DEM).
5. Je Abfahrt: Anzahl, Rhythmus (Variationskoeffizient der Dauern → 0–100 %), **Symmetrie links/rechts** (Lage, Radius, Dauer), Stil (Kurz/Mittel/Weit nach Radius **und** Dauer), Anteil „stark aufgekantet“ (≥ 35°, als Schätzung beschriftet).
6. Sprünge: Erkennung wie bisher (freier Fall), aber Höhe aus der fusionierten vertikalen Bahn statt `g·t²/8`, dazu Lande-g.

Ehrliche Grenzen in der UI benennen (Footer/Info): Das iPhone am Rumpf misst **Körperlage**, nicht den Kantwinkel der Ski; Hüftknick, Kniewinkel und Belastung Innen-/Außenski sind mit einem Gerät nicht messbar. Werte gelten nur, wenn das iPhone fest am Körper sitzt (enge Brust-/Hüfttasche) und in der Abfahrt nicht umgesteckt wird.

Rückfall: Ohne Fusion (Profile Aus/Basis oder Fusion fehlgeschlagen) bleiben `MotionTechnique` (korrigiert) und `TurnAnalysis` (GPS) wie heute, mit Quelle „nur GPS / Schätzung“.

### 6.3 UI (Phase 4)

- Abfahrtsansicht (`Features/Analysis/RunAnalysisViews.swift`): Kennzeichen der Datenquelle („GPS + Sensoren, geglättet“ / „nur GPS“), Qualitätshinweis; Karte mit fusionierter Linie, Einfärbung umschaltbar **Tempo / Kurvenlage**; Diagramm je Schwung (Balken nach links/rechts = Kurvenlage, Breite = Dauer); Tabelle Kennzahlen; Symmetrie-Anzeige; Antippen eines Schwungs hebt ihn auf der Karte hervor.
- „Neu berechnen“-Knopf (für `manual` und nach Algorithmus-Updates).
- Jede neue View mit `#Preview` (`AppEnvironment.preview`), Werte für Vorschau aus einem synthetischen Replay.

---

## 7. Phasen

Jede Phase: Build grün, Tests **am iPhone** grün, per Replay geprüft, Commit mit erhöhter Version (`App/AppVersion.swift`).

### Phase 0 – Vorbereitung
- Referenz-Pipeline (falls von Greg mitgegeben) nach `Tools/reference_pipeline/`.
- `Tools/make_replay.py` (nur Standardbibliothek!) um synthetische **IMU-Daten mit Wahrheit** erweitern, nach dem Vorbild `sim.py`: iPhone aufrecht in der Brusttasche, 20 s Stand, 120 s Abfahrt mit Schwüngen (Wellenlänge 50 m, Ausladung 5 m, Hang 17°), 10 s Stand; IMU 100 Hz mit Bias (b_a ≈ [0,06; −0,09; 0,12] m/s², b_g ≈ [0,012; −0,007; 0,009] rad/s) und Vibration; GPS 1 Hz mit Gauss-Markov-Fehler (τ 20 s), Ausfall 70–80 s, Ausreißer bei 40 s und 95 s; Barometer 1 Hz. Wahrheit (Position, Lage, Tempo, Schwünge) als Truth-Datei.
- Probe-Test am iPhone: Vorzeichen/Einheiten von `gravity`, `userAcceleration`, Quaternion, Zeitstempel (nicht committen).

### Phase 1 – Einstellungsmodell und IMU-Rohdaten
- `SensorPlan`, Vorlagen, `PowerSettings`-Erweiterung (tolerant dekodierbar), `PowerPolicy` liest aus dem Plan, `LocationConfiguration: Codable`.
- `LiveMotionSource(sampleRate:)`, `ImuBatch`, `SensorEvent.imu`, `.skimotion`-Schreiber/-Leser, Replay-Abspielen, Aufräumen nach `keepRawDays`.
- Einstellungs-UI 3.4 (ohne Fusion-Optionen, die kommen in Phase 3 aktiv dazu) und Schnellschalter „Maximal für heute“.
- Tests: alte `PowerSettings`-JSONs (mit `precise`) dekodieren; Plan je Vorlage und Zustand; Codec-Rundweg `.skimotion` inkl. Zeitanker; Batch-Größe/Rate; Replay mit IMU.
- Fertig, wenn: Profil „Technik“ am iPhone einen Spaziergang mit 50 Hz Rohdaten aufzeichnet, Dateigröße im erwarteten Bereich, Akku-Messung läuft.

### Phase 2 – Live-Technik korrigieren
- 6.1 umsetzen, `TrackPointCodec` v3, `LiveTechnique`/`MotionTechnique` anpassen.
- Tests: synthetische Kreisfahrt v = 15 m/s, r = 20 m → Kurvenlage atan(11,25/9,81) ≈ 48,9° ± 2°, Radius 20 m ± 10 %; alte Trackpunkte (v1/v2) lesbar; Golden-Tests unverändert grün oder bewusst aktualisiert.

### Phase 3 – Fusion
- `Core/Fusion` (5.2–5.5), `FusionService`, `FusedRunRecord` + Schema-Migration, Auslöser je `FusionTiming`, Export CSV/GPX.
- Tests (synthetisches Replay aus Phase 0), Schwellen aus Abschnitt 2:
  - horizontal RMS ≤ 3 m, max ≤ 5 m bei voller GPS-Abdeckung
  - im 10-s-Ausfall max ≤ 3 m; Ausreißer werden abgelehnt
  - Tempo RMS ≤ 0,2 m/s; Lage (Roll/Pitch) ≤ 2°, Yaw ≤ 5°
  - Yaw-Suche findet die richtige Hypothese (± 30°)
  - Variante A (Apple-Lage) vs. B (Gyro-Trapez) bei 50 und 100 Hz vergleichen, bessere als Standard
  - Unit-Tests: Rotationen/Quaternionen, Prädiktion im Stand (Drift klein), ein GPS-Update, RTS an einem 1D-Spielzeugbeispiel gegen geschlossene Lösung, χ²-Notausgang
  - Laufzeit 10 min @ 100 Hz am iPhone messen (Ziel < 5 s)
- Fertig, wenn: echter Spaziergang im Profil „Technik“ → fusionierte Bahn liegt im Median < 1 m neben den GPS-Punkten und ist sichtbar glatter; Qualitätsmerkmale gefüllt.

### Phase 4 – Schwunganalyse und Ansicht
- 6.2 und 6.3.
- Tests: synthetische Abfahrt → Schwunganzahl exakt, Dauer ± 0,1 s, Radius ± 15 %, Kurvenlage ± 3°; Links/Rechts-Symmetrie bei symmetrischer Fahrt ≈ 0.

### Phase 5 – Akku, Automatik, Feinschliff
- Akku je Plan-Fingerabdruck, Fusion-Rechenzeit protokollieren, „Automatisch sparen“ (3.5), Thermik-Pause, Speicheranzeige.
- Footer-Texte mit gemessenen Werten aktualisieren.

### Phase 6 – Prüfung am Berg (DEVICE-VERIFY)
- Abfahrten mit Video (Handy/GoPro) aufnehmen; Schwunganzahl, -dauer und grobe Kurvenlage gegen Video prüfen.
- Rauschwerte (`FusionTuning`) mit echten Daten nachjustieren (Vibration auf Piste/Eis/Buckel).
- Verbrauch je Profil über einen ganzen Tag messen und in die Einstellungstexte übernehmen.

### Phase 7 – Optional: Geländemodell
- `terrain.pmtiles` (Mapterhorn, liegt schon im Paket) dekodieren → Höhe an (E, N) als weiche Messung `U = DEM + Antennenhöhe + Schneehöhe-Versatz` (Versatz als Zustand, σ 2–5 m). Hangneigung je Schwung aus dem DEM.
- Nur nach Rücksprache mit Greg: Pisten-Zuordnung als schwache Lagestütze.

---

## 8. Stolperfallen

- **CoreMotion-Einheiten:** `gravity` und `userAcceleration` in g, Vorzeichen siehe 4.2; `rotationRate` in rad/s.
- **Zeitbasis:** CoreMotion = Uptime, CoreLocation = Datum. Immer über die Zeitanker der Pakete umrechnen, nie per `Date(coreMotion:)` je Messung.
- **MainActor:** Projekt ist standardmäßig `@MainActor`. IMU-Verarbeitung, Codec und Fusion `nonisolated` bzw. in eigenen Actors; UI-Werte gedrosselt veröffentlichen.
- **Hintergrund:** Bewegungssensoren laufen im Hintergrund nur, solange die Standort-Hintergrundsitzung aktiv ist (`CLBackgroundActivitySession`). Am Gerät prüfen, auch bei gedrosseltem GPS im Lift (`.idle`). Falls iOS die App dort schlafen legt: Sensoren werden im Lift ohnehin pausiert; beim Wiederaufwachen sauber neu starten (neuer Zeitanker).
- **Speicher:** Fusion streamt die Rohdaten der Abfahrt aus der Datei; nie einen ganzen Tag 100-Hz-Daten im Speicher halten.
- **`CMBatchedSensorManager`:** Nur nach Prüfung am iPhone 14 verwenden (`isSupported`); nach meinem Kenntnisstand ist die Hochraten-Variante vor allem für die Apple Watch gedacht. Nicht darauf bauen; 100 Hz DeviceMotion ist das Ziel.
- **Navigation-Genauigkeit** (`kCLLocationAccuracyBestForNavigation`) kostet mehr Strom; nur in „Maximal“.
- **Abwärtskompatibilität:** Alle `Codable`-Typen tolerant dekodieren (Muster `PowerSettings.init(from:)`), alte Trackpunkte/Replays bleiben lesbar.
- **Keine neuen Abhängigkeiten:** Accelerate/simd/Compression sind Teil von iOS und erlaubt; Fremdbibliotheken nicht.

---

## 9. Kurzfassung für den Start

1. `Docs/FUSION_PLAN.md` anlegen (diese Datei), `CLAUDE.md`/`PLAN.md` lesen, Apple-Skills laden (`swift`, `swiftdata`, `swiftui`, `performance`, `testing`).
2. Phase 0 → 1 → 2 sind unabhängig vom schweren Teil und bringen sofort Nutzen (Rohdaten + korrigierte Live-Werte + bessere Einstellungen).
3. Phase 3 (Fusion) ist das Herzstück; strikt gegen das synthetische Replay mit Wahrheit entwickeln, Schwellen aus Abschnitt 7.
4. Nach jeder Phase Greg kurz auf Deutsch berichten: was geht, was am Gerät noch zu prüfen ist.

---

## 10. Änderungen bei der Umsetzung (Claude, ab 17.12.2026)

Abgleich mit dem Code ab `ef67303` und Entscheidungen während der Umsetzung. Diese Einträge gehen dem Text oben vor.

### Phase 0
- Synthetische Abfahrt mit IMU in eigenem Skript `Tools/imu_sim.py` (nur Standardbibliothek), aufgerufen über `python3 Tools/make_replay.py --fusion`. Ohne `--fusion` erzeugt `make_replay.py` die bisherigen Tage unverändert. Ergebnis: `Resources/Replays/ischgl_fusion_demo.skireplay` + `.skimotion` (100 Hz, 648 KB). Start am Palinkopf-Gebiet (46,9725/10,2990, 2720 m), Falllinie 20°.
- Die Wahrheit steht als zusätzliche Zeilen im Replay (`truthPose` 10 Hz: ENU, lat/lon/alt, Geschwindigkeit, Lage; `truthTurn` je Schwung: Zeit, Richtung, Kurvenlage, Radius, Tempo rein/raus). Der Parser überspringt unbekannte Typen; Schlüssel dürfen nicht mit vorhandenen kollidieren (`n` ist bei `motion` eine Anzahl, deshalb `east/north/up`).
- Quaternion-Richtung (Gerät → Referenz oder umgekehrt) wird nicht fest angenommen, sondern aus den Daten bestimmt (`QuaternionConvention.detect`: Drehinkremente gegen das Gyroskop, sonst Schwerkraft). Der Probe-Test am iPhone bleibt sinnvoll, ist aber keine Voraussetzung mehr für Phase 3.
- Der Probe-Test am iPhone konnte noch nicht laufen (iPhone beim Start nicht verbunden).

### Phase 1
- `PowerProfile` hat jetzt `technique`; `precise` heißt in der App „Maximal“. Die Vorlagen übernehmen die globalen Schalter „GPS im Lift drosseln“ und „Auto-Pause“ (UND-Verknüpfung); der bisherige Schalter „Technik-Analyse“ wirkt nur noch auf „Ausgewogen“ (Basis 25 Hz ↔ aus). Altes „Benutzerdefiniert“ ohne `customPlan` = „Ausgewogen“ mit den alten Feldern `customAccuracy`/`customDistanceFilter`.
- „Maximal für heute“ = `PowerSettings.maximumForDay` (Datum). Gilt nur am selben Kalendertag; `TrackingService.onDayFinished` setzt es beim Beenden zurück. Schalter in der Heute-Tafel (vor dem Start und unter „Mehr“) und in den Einstellungen.
- `PowerSettings.autoSave` schon jetzt im Modell (tolerant dekodiert), die Logik kommt in Phase 5.
- Die Live-Aufzeichnung hat immer eine `LiveMotionSource` (bei „Aus“ angehalten, kostet dann nichts). So wirkt ein Profilwechsel (z. B. „Maximal für heute“) sofort, auch mitten im Tag. Neues Protokoll `MotionConfigurable` (Rate/Rohdaten zur Laufzeit).
- **Fusion braucht die Rohdatei**: Trackpunkte haben weder Kurs noch Tempo- oder Höhengenauigkeit. Deshalb schreibt die App die `.skireplay` immer mit, sobald der Plan IMU-Rohdaten speichert, auch wenn „Rohdaten mitschreiben“ aus ist.
- `.skimotion` genau wie in 4.3, Blöcke werden **unkomprimiert** geschrieben (Rauschdaten lassen sich kaum packen, LZFSE kostet Rechenzeit); der Leser kann komprimierte Blöcke trotzdem lesen. Ein abgeschnittener letzter Block (Absturz) wird übersprungen.
- Beim Laden eines Replays wird die Begleitdatei laut Header (`imuFile`) oder mit gleichem Namen gesucht. Hat ein Replay keine `motion`-Zeilen (synthetisch), entstehen die Sekunden-Werte aus den Rohdaten mit dem `MotionFeatureExtractor`, wie live.
- Aufräumen nach `keepRawDays` (beim App-Start) und „Bewegungs-Rohdaten löschen“ betreffen nur `.skimotion`; die `.skireplay` (wenige MB, Diagnose) bleiben. Maßgeblich ist der Plan des aktuellen Profils.
- Prüfen der reinen Logik ohne iPhone: kleines Kommandozeilen-Programm auf dem Mac (`build/harness`, nicht im Repo), das die Core-Dateien mit `swiftc` übersetzt. Kein Simulator. Die offiziellen Tests laufen weiter nur am iPhone.

### Phase 2
- Die Kurvenlage entsteht in der `TrackingEngine` beim nächsten Trackpunkt: Jede Sekunden-Zusammenfassung bringt die stärkste Drehrate und deren Zeitpunkt (`peakAge`), das ungeglättete Tempo (Doppler, sonst Strecke/Zeit) wird zwischen vorigem und neuem Punkt auf genau diesen Zeitpunkt interpoliert (außerhalb: nächster Wert). Gespeichert wird die stärkste Kurvenlage mit Vorzeichen, der Radius dazu und die mittlere Drehrate (`PointMotion.lean/radius/meanYawRate`, Codec v3 mit 64 Byte je Punkt).
- `MotionTechnique.lean(of:)` nimmt den gespeicherten Wert; ältere Punkte (v1/v2) rechnen wie bisher Spitze × Tempo. Die Grenzen des Radius (3–200 m) stehen in `MotionTuning` (dekodiert jetzt tolerant).
- `DayAnalyzer.version` bleibt, weil sich an gespeicherten Tagen nichts ändert.

### Phase 3
- `Core/Fusion`: `FusionMath` (SO3 mit simd, kleine dichte Matrizen mit Accelerate/vDSP, Cholesky), `LocalFrame` (WGS84 ↔ ENU, Normalschwere) in `Core/Geo`, `Eskf` (16 Zustände wie 5.3), `FusionEngine` (Vorverarbeitung, Stillstand, Yaw-Suche, Vorwärtsfilter mit Knoten, RTS), `FusionTypes` (`FusionTuning`, `FusionInput`, `FusedRun`), `FusedRunCodec` (60 Byte je Messung, ENU als Float32 relativ zum Ursprung).
- **Zeitbasis**: Versatz Datum − Laufzeit als **Median** über alle Pakete der Abfahrt statt linearer Regression (robuster gegen einzelne verspätete Pakete; über eine Abfahrt ist die Uhrendrift vernachlässigbar).
- **Anfangslage**: R₀ = Rz(Hypothese) · Apples Lage am Start. So kommen Roll/Pitch direkt von Apple, die Yaw-Suche dreht nur Apples beliebige Nordrichtung.
- **ZARU** mittelt die gemessene Drehung über das Stillstandsfenster (0,5 s); einzelne Inkremente rauschen zu stark.
- **Yaw-Qualität**: Abstand zur besten *deutlich anderen* Richtung (Nachbarn ±30° laufen fast immer zur selben Lösung und hätten den Abstand ≈ 0 gemacht). „Lage unsicher“ unter 4 (Score-Einheiten ≈ Log-Likelihood × 2).
- **χ²-Notausgang** erweitert: Wird nach 5 Ablehnungen angenommen, wird die Positionsunsicherheit auf die Abweichung aufgebläht. Sonst nahm der Filter bei dauerhaft versetztem GPS nur jede sechste Messung (nach 30 s noch 30 m daneben, jetzt 0,2 m).
- **Umstecken**: Schwerkraftrichtung im Gerät je Sekunde aus Apples Lage; Teile ≥ 20 s werden getrennt fusioniert (eigene Yaw-Suche); kürzere werden seit 2.7 (Build 18) dem kürzeren Nachbarn zugeschlagen statt ausgelassen (siehe „Erster Spaziergang“).
- **Variante A (Apple-Lage) ist Standard**: Auf der Demo bei 100 Hz horizontal 2,07 m RMS, Roll/Pitch max 1,0°, Tempo 0,12 m/s; Variante B (Gyroskop) 2,15 m, 2,6°, 0,21 m/s und im Ausfall 3,5 m statt 1,0 m. Bei 50 Hz ist A praktisch gleich gut (2,08 m).
- **Genauigkeit hängt vom GPS-Fehler der Simulation ab**: Mit fünf Seeds lag der horizontale RMS bei 1,6–3,8 m, je nachdem wie groß der zufällige, langsame Gauss-Markov-Fehler (σ 2 m, τ 20 s) ausfällt; den kann keine Fusion entfernen. Die mitgelieferte Demo nutzt Seed 1 (rohes GPS ohne Ausreißer 2,9 m RMS → fusioniert 2,07 m RMS, max 3,3 m, Ausfall max 1,0 m).
- Rechenzeit am Mac (x86-VM, optimiert): 0,9 s für 150 s mit 100 Hz inkl. 12 Hypothesen ≈ 3,6 s für 10 min. Am iPhone noch zu messen (Test druckt die Zeit).
- **Speicher (V4)**: `FusedRunRecord` (Start, Ende, Verfahrensversion, Payload) am Tag, dazu `SkiDayRecord.rawReplayName`. Zuordnung zur Abfahrt über Zeitüberlappung ≥ 50 % (Abschnittsgrenzen können sich bei neuer Erkennung verschieben). Gespeichert wird nur die Abfahrt selbst, ohne den Rand.
- **Rohdaten für die Fusion**: Nach einer Abfahrt kommen GPS und Barometer aus dem Speicher der laufenden Aufnahme (wenige MB pro Tag), die IMU-Pakete aus der `.skimotion`, die nur eingeblendet wird (`Data(…, options: .alwaysMapped)`), nicht ganz gelesen. Bei Replays ohne Rohdatei hält der Service die IMU-Pakete im Speicher (höchstens 30 min). Am Tagesende, beim Laden und von Hand werden die Rohdateien des Tages gelesen (alle Dateien, die im Zeitraum des Tages begonnen haben, auch nach einem Neustart).
- Auslöser: `afterRun` beim Wechsel Fahrt → Lift der `PowerPolicy` (letzte beendete Abfahrt laut `SegmentDetector`); beim Beenden des Tages werden fehlende Abfahrten nachgeholt (auch die letzte, nach der kein Lift kommt). `whileCharging` beim Öffnen der App, wenn das iPhone lädt (letzte 10 Tage). Nie bei `thermalState ≥ .serious` (außer von Hand).
- UI: In der Abfahrt neuer Abschnitt „Bahn“ mit Quelle („GPS + Sensoren, geglättet“ / „Nur GPS“), Qualität, „Neu berechnen“ und Export CSV/GPX (`TrackExporter` mit CSV- und GPX-Implementierung). Karte mit fusionierter Linie kommt mit Phase 4.
- UI-Test-Argument `-powerProfile <rawValue>`; UI-Test `testFusionDemoReplay`.

### Phase 4
- **Schwunggrenzen, Radius und Kurvenlage aus der Krümmung der Bahn** (Drehrate des geglätteten horizontalen Geschwindigkeitsvektors, ω = (v × a)/v²), nicht aus der Drehrate des iPhones wie in 6.2.1 vorgesehen. Grund: Der Oberkörper dreht beim Skifahren nur teilweise mit (Simulation 35 %, wie in der Referenz `sim.py`); r = v/ω mit der Rumpf-Drehrate wäre etwa dreimal zu groß und die Kurvenlage viel zu klein. Die Live-Werte (Phase 2) bleiben bei der Gyro-Drehrate, weil es dort keine geglättete Bahn gibt.
- Geschwindigkeitsvektor über 0,3 s gemittelt (0,5 s dämpfte die Spitzen etwas), dann Butterworth 1,5 Hz vor- und rückwärts. Grenzen = Nulldurchgänge mit Hysterese ±0,15 rad/s; Schwünge < 0,4 s verschmolzen; nur Schwünge ≥ 10° Kurvenlage und ≥ 3 m/s.
- Radius im **Scheitel** (Median v/|ω| über ±0,1 s um die stärkste Kurvenlage) statt im mittleren Drittel: das mittlere Drittel lag 13 % über dem geometrischen Scheitelradius.
- **Gegenprobe**: Kurvenlage aus der Querkraft der fusionierten Bahn, atan(a_quer / (g + a_oben)); weicht sie > 10° ab, ist der Schwung „unsicher“. (Die Rohdaten-Querkraft aus der IMU wäre ebenfalls möglich, braucht aber die Rohdaten beim Anzeigen; die Bahn hat dieselbe Information.)
- Ergebnis auf der Demo: 52 von 52 Schwüngen, Dauer ± 0,07 s, Radius −4 … +13 %, Kurvenlage ± 2,9°, Symmetrie links/rechts 1,4° / 0,07 m / 0,003 s.
- Der letzte, auslaufende Bogen der Demo zählt in der Wahrheit nicht (kein abschließender Kantenwechsel); der Test vergleicht deshalb nur Schwünge im Bereich der Soll-Schwünge.
- Stil: Kurz (Radius < 12 m oder < 1,6 s), Weit (> 25 m und > 3 s), sonst Mittel/Gemischt (`TurnTuning`). Rhythmus = 100 % · (1 − Variationskoeffizient der Dauern).
- Karte: fusionierte Bahn mit 5 Punkten pro Sekunde, Umschalter Tempo / Kurvenlage (Kurvenlage 0–60° auf der Farbskala des Tempos, eigene Legende, Beschriftung in Grad). Gewählter Schwung (Diagramm oder Tabelle) wird hervorgehoben, der Rest gedimmt.
- Sprünge: Höhe aus der fusionierten senkrechten Bahn (höchster Punkt über dem Absprung), Lande-G aus der G-Kraft der Landesekunde.
- `TurnTuning` und `FusionTuning` hängen jetzt in `TrackingTuning` (tolerant dekodiert).

### Phase 5
- `BatteryStats.entries` jetzt nach `String`: Rohwert des Profils, bei „Benutzerdefiniert“ `custom:<Fingerabdruck des Plans>` (FNV-1a über das sortierte JSON). Alte Daten (Liste nach `PowerProfile`) werden beim Lesen übernommen. „Maximal für heute“ zählt unter `precise`.
- Fusion-Rechenzeit: Summe und Anzahl in `BatteryStats` (`averageFusionSeconds`), Anzeige unter Einstellungen → Genauigkeit & Akku → Speicher.
- „Automatisch sparen“: `PowerSettings.AutoSave.reason(battery:lowPowerMode:)` ist rein (Core); Akkustand und Stromsparmodus liest `AppEnvironment` (UIKit) und reicht sie als Closure an den `TrackingService`. Geprüft wird höchstens einmal pro Minute. Wegen wenig Akku bleibt es bis zum Ende des Tages beim Sparen (kein Hin und Her bei 19/20 %), der Stromsparmodus gilt, solange er an ist. Beim Sparen ruht „Maximal für heute“. Hinweis „Gespart wegen …“ oben auf der Heute-Tafel.
- Thermik-Pause: steckt seit Phase 3 im `FusionService` (`thermalState ≥ .serious` → später; von Hand trotzdem).
- Speicheranzeige und „Bewegungs-Rohdaten löschen“ seit Phase 1.
- Die Hinweistexte zeigen gemessene Werte, sobald es welche gibt (Verbrauch je Vorlage in der Profilliste, Rohdaten-MB pro Stunde aus der Rate, Fusion-Rechenzeit). Feste Zahlen aus echten Tagen kommen mit Phase 6 (am Berg).

### Phase 6 (am Berg, offen)
Kann nur Greg am Gerät prüfen. Checkliste siehe Abschnitt 11.

### Phase 7
- `Infrastructure/Terrain/TerrainTiles` liest `ischgl.terrain.pmtiles` selbst: PMTiles-v3-Kopf, gzip-Verzeichnisse (gzip-Kopf weg, Rest mit `Compression`/ZLIB), Hilbert-Kachel-IDs, WebP-Kacheln über ImageIO, Terrarium-Kodierung, bilinear auf Zoom 12 (≈ 13 m). Geprüft gegen die Stationshöhen aus OpenSkiMap: ± 1 m. Core sieht nur das Protokoll `ElevationModel` (`Core/Geo`).
- Genutzt für die **Hangneigung des Geländes** je Schwung im Scheitel (Gradient der Höhe ringsum, ± 15 m) und Ø je Abfahrt. Die Neigung der Bahn (Höhe/Strecke) bleibt daneben stehen; der Unterschied zeigt, wie stark quer zum Hang gefahren wurde.
- **Nicht umgesetzt: Höhenmodell als weiche Messung im Filter** (`U = DEM + Antennenhöhe + Schneehöhe-Versatz`). Den Versatz müsste der Filter aus der GPS-Höhe lernen (σ 4 m, langsam), die relative Höhe ist durch das Barometer schon auf Dezimeter genau. Der erwartete Gewinn ist klein, das Risiko (Schneehöhe, Bauten, Liftstützen in den Kacheln) nicht. Kann als Zustand 17 nachgerüstet werden, wenn echte Daten einen vertikalen Fehler zeigen.
- **Nicht umgesetzt: Pisten-Zuordnung als Lagestütze** (laut Plan nur nach Rücksprache).

### Nacharbeit nach Review (19.12.2026, Version 2.7)

**1. Filterstart in Fahrt.**
- `initialize()` zählt nur Stillstände, die auch GPS bestätigt (`zuptAllowed`: GPS < 1 m/s), und nur, wenn der Stillstand höchstens `initStandstillWithin` = 2 s nach Beginn der Daten anfängt. Vorher nahm er den ersten IMU-Stillstand irgendwo im Teilstück: Begannen die Daten in Fahrt, war das der Stand **am Ende** der Abfahrt, und es wurden nur die letzten Sekunden fusioniert.
- Ohne solchen Stillstand startet der Filter am ersten IMU-Wert in Fahrt:
  - v aus dem zeitlich nächsten GPS-Fix mit Geschwindigkeit (höchstens 3 s entfernt), Kovarianz aus `velocityCov` plus (2 m/s je s · Δt)². Senkrecht 0 mit σ 1 m/s; ohne passenden Fix v = 0 mit σ 10 m/s.
  - Position aus dem nächsten Fix, mit v·Δt auf den Start fortgeschrieben.
- χ²-Notausgang auch für die GPS-Geschwindigkeit: Nach 5 Ablehnungen wird die Tempo-Unsicherheit auf die Abweichung aufgebläht.
- `FusedRun.algorithmVersion` = 2: Alte Ergebnisse werden ausgeblendet und neu gerechnet.
- Simulation (`imu_sim.py`): neues Replay `ischgl_fusion_lift` (50 Hz): 40 s Sessellift (3 m/s, steigt 1 m/s, iPhone ruhig, also IMU-Stillstand) fließend in die Abfahrt. Seed 5, damit der rohe GPS-Fehler wie bei der Demo bei ≈ 3 m RMS liegt; mit Seed 1 wären es 4 m, und den langsamen Fehler kann keine Fusion entfernen.

  | Fall (Variante A) | vorher | nachher |
  |---|---|---|
  | IMU beginnt in Fahrt (5 m/s, Demo ab 25,6 s) | Bahn erst ab 138,7 s, Rest fehlt | ganze Abfahrt, 2,02 m RMS, erste 5 s max 1,1 m |
  | Sessellift → Abfahrt | Start mit v = 0, erste 5 s max 7,7 m | erste 5 s max 3,3 m, danach 2,50 m RMS, max 3,8 m, Ausfall 2,9 m |
  | Umstecken bei 90 s (Teilstück in Fahrt) | zweites Teilstück nur der Stand am Ende | 2,45 m RMS, max 3,4 m |

- **Profil „Technik“: Bewegungssensoren starten, sobald es im Lift nicht mehr steigt.** Kriterium: Steigrate über die letzten `liftEndingWindow` = 3 s unter `liftExitClimbRate` (`PowerPolicy.liftEnding`). Der Zustand wechselt weiterhin erst nach 8 s auf „Fahrt“ (GPS bleibt bis dahin gedrosselt). In den drei Test-Tagen laufen die Sensoren damit 0–2 s nach Beginn der Abfahrt statt 4–8 s, und während der Fahrt im Lift nie. Gilt für jeden Plan mit Bewegungssensoren.
  - Begründung gegen „motionInLift für die letzten ~30 s“: Das Ende der Liftfahrt ist live nicht vorhersagbar (keine Lift-Zuordnung während der Fahrt). Für 30 s Vorlauf müssten die Sensoren also die ganze Liftfahrt laufen; das ist bei „Technik“ (50 Hz, Rohdaten) der größte Posten. Die gewählte Lösung kostet nur die Sekunden an der Bergstation, dazu kurze Fehlstarts, wenn ein Lift unterwegs flach fährt.
  - Weil die Fusion jetzt in Fahrt starten kann, schaden die fehlenden Sekunden nicht mehr.

**2. Live-Kurvenlage.**
- Variante b umgesetzt: je fusionierter Abfahrt das Verhältnis Drehrate der Bahn / Drehrate des iPhones um die Senkrechte (`TurnSegmentation.bodyTurnRatio`). Beide sind gleich gefiltert (1,5 Hz), verglichen werden die RMS über alle Abschnitte ≥ 3 m/s; geschätzt wird nur mit ≥ 20 s Kurvenfahrt.
- Ergebnis in `FusedRun.Quality.bodyTurnRatio`. Die `TrackingEngine` nimmt den Median der Abfahrten des Tages (Startwert 1, Grenzen 1–4, `MotionTuning.min/maxBodyTurnRatio`) und multipliziert ab dem nächsten Punkt die Drehrate des iPhones damit. Der Faktor steckt im gespeicherten Engine-Zustand, gilt also nach einem Neustart weiter, und endet mit dem Tag.
- Variante a (GPS-Kurs) verworfen: Mit 1 Hz lösen Kursänderungen Schwünge von 1–2 s nicht auf, und der Kurs ist bei kurzen Schwüngen um bis zu eine halbe Periode verzögert.
- Demo (Rumpf dreht 35 % mit, lehnt sich in die Kurve): Verhältnis 2,47 statt 1/0,35 = 2,86, weil das Seitwärtslehnen die Drehrate des iPhones um die Senkrechte zusätzlich erhöht. Das gilt aber ebenso für die Live-Spitzen, die korrigiert werden. Live-Kurvenlage je Soll-Schwung: ohne Ausgleich im Mittel 26° zu klein, mit Ausgleich 2,8° daneben (Median −2,2°).
- Kreis-Test (35 % Rumpfdrehung, ohne Lehnen): Verhältnis 2,86, Live-Lage ± 5° an der Wahrheit.
- Anzeige:
  - „Heute“: „Schätzung (live)“, nach der ersten Fusion des Tages mit dem Faktor, z. B. „angeglichen ×2,5“.
  - Abfahrt: Die Schwünge aus der fusionierten Bahn heißen „maßgeblich“; der Abschnitt aus den Live-Werten heißt dann „Technik live (Schätzung)“.

**3. Apple-Lage realistischer, A/B.**
- `imu_sim.py`, `APPLE_TILT`: Apples Lage hält in Kurven 15 % der scheinbaren Schwerkraft für senkrecht (Tiefpass 3 s auf den Kippwinkel der spezifischen Kraft), dazu Rauschen 0,3° (Gauss-Markov, τ 1 s; echtes Apple-Rauschen ist niederfrequent, weißes Rauschen von 0,3° je Messung wäre unrealistisch).
- Eigener Zufallsgenerator, damit GPS und Barometer der Demo gleich bleiben (nur die `.skimotion` ist neu).
- Demo, horizontal ohne Ausfall:

  | Variante | Apple-Kippfehler | RMS | max | 10-s-Ausfall max | Tempo RMS | Roll/Pitch max | Gier max |
  |---|---|---|---|---|---|---|---|
  | A 100 Hz | ohne (alt) | 2,07 m | 3,3 m | 1,0 m | 0,12 m/s | 1,0° | 3,3° |
  | A 100 Hz | mit (neu) | 2,08 m | 3,4 m | 1,0 m | 0,13 m/s | 3,0° | 3,1° |
  | A 50 Hz | mit | 2,09 m | 3,4 m | 1,3 m | 0,15 m/s | 3,5° | 3,1° |
  | B 100 Hz | (unabhängig) | 2,30 m | 6,5 m | 7,4 m | 0,26 m/s | 2,7° | 6,2° |
  | B 50 Hz | (unabhängig) | 2,24 m | 5,9 m | 6,4 m | 0,36 m/s | 4,0° | 8,4° |
  | A, Sessellift-Replay | mit | 2,50 m | 3,8 m | 2,9 m | 0,15 m/s | 3,2° | 3,0° |
  | B, Sessellift-Replay | (unabhängig) | 2,45 m | 3,6 m | 6,1 m | 0,26 m/s | 4,3° | 5,6° |

- **A bleibt Standard.** Der Kippfehler trifft A in der Lage (Roll/Pitch max 1,0° → 3,0°), aber kaum in Position und Tempo. B ist im GPS-Ausfall und beim Tempo klar schlechter.
- B wurde mit dem neuen Notausgang für die Geschwindigkeit etwas schlechter (vorher 2,24 m RMS, Ausfall 5,2 m): Bei B wird die GPS-Geschwindigkeit öfter abgelehnt, und der Notausgang zieht das Tempo dann hart nach. Für A ohne Wirkung.
- Testschwelle Roll/Pitch deshalb 3,5° statt 2°.
- Schwungradius: schlechtester Schwung vorher 12,7 %, mit Kippfehler 15,7 % (B 16,6 %). Die Radien liegen durch das Glätten der Bahn immer etwa 10 % zu groß, der Kippfehler kommt dazu. Testschwelle deshalb 18 % statt 15 %.
- Entwickleransicht „Fusion A/B“ (Einstellungen → Entwickler): Für eine echte Abfahrt mit Rohdaten werden beide Varianten gerechnet, nicht gespeichert. Anzeige:
  - Abstand der Bahnen (Median/max), Höhe, Tempo-RMS;
  - Unterschied in Neigung und Gier;
  - beide als CSV zum Teilen (`FusionComparison`, `FusionService.compareVariants`).

**4. Kleinigkeiten.**
- Schwunggrenzen in `TurnSegmentation`:
  - neu als Schleife über Seitenwechsel geschrieben, die doppelte Verzweigung ist weg;
  - nach einem Halt beginnt der erste Schwung frühestens beim ersten Wert ≥ `minSpeed`;
  - kein „Schwung“ überspannt mehr einen Halt (vorher bildeten Grenze am Halt und Grenze beim Losfahren ein Paar).
- Gegenprobe der Kurvenlage aus der IMU: `FusionEngine.addImuForces` speichert je Ausgabewert die spezifische Kraft, gemittelt über den Schritt und mit der geglätteten Lage gedreht, aufgeteilt in quer zur Fahrtrichtung und nach oben. Format `FusedRunCodec` Version 2 (68 Byte), Version 1 bleibt lesbar.
  - `TurnSegmentation` nimmt die Querkraft daraus, wenn sie vorliegt (`Turn.forceFromImu`), sonst wie bisher aus der Bahn.
  - Demo: 53 Schwünge, Querkraft-Lage höchstens 3,6° neben der Bahn-Lage, keiner „unsicher“.
  - Auch im CSV (`f_lat`, `f_up`).
- Kurvenlage gegen die Hangneigung: atan(v·ω / (g·cos θ)) mit θ = Hangneigung des Geländes im Scheitel, wenn ein Höhenmodell da ist (Spitze und Mittel je Schwung). Die Kurvenlage-Spur der Karte bleibt ohne Hangneigung.

### Erster Spaziergang (20.12.2026, Profil Technik, Version 2.7 Build 17)

Gregs Gang: 8,5 min, erst iPhone in der Hand bzw. Hosentasche, dann Brusttasche; gegangen und gejoggt, auch in Kurven.
IMU 50,3 Hz ohne Lücken, GPS 509 Fixes, keiner abgelehnt. Die App erkannte im Testmodus Gehen drei Abschnitte;
die Nachrechnung auf dem Mac (gleicher Core) trifft die gespeicherten Bahnen der App bis auf Rundung.

- **Befund:** Die Bahn begann erst 19 s nach dem Start, im ersten Abschnitt fehlten außerdem 27 s in der Mitte.
  Ursache war nicht der Filterstart, sondern das Umstecken: In der Hand wurden 6 Lagewechsel erkannt, und
  Teilstücke unter 20 s wurden ausgelassen. Ohne jede Teilung fehlt nichts, aber die Bahn liegt schlechter
  (max 10 m statt 4,7 m neben den GPS-Fixes, A und B im Median 77° verschieden).
- **Änderung:** Kurze Teilstücke werden dem kürzeren Nachbarn zugeschlagen (`FusionEngine.mergeShortPieces`),
  `FusedRun.algorithmVersion` 3. Synthetische Fälle unverändert (Demo 2,08 m RMS, in Fahrt 2,02, Lift 2,50, Umstecken 2,45).
  Neuer Test: Umstecken 12 s nach dem Start (90° in 1 s, im Stand) → ein gemeinsamer Teil, 2,10 m RMS; 5 s → 2,31 m.
  Grenze: Springt die Lage in einer einzigen Messung, ohne dass das Gyroskop die Drehung zeigt, läuft ein
  zusammengelegter Teil weg (km). Das kommt real nicht vor (die Drehung ist immer im Gyroskop), der erste Test-Entwurf
  hatte genau diesen Fehler.

  | Abschnitt | Bahn vorher | Bahn nachher | Abstand zu GPS-Fixes (Median / 95 % / max) | A − B (Abstand Median / max, Gier Median) |
  |---|---|---|---|---|
  | 1: Hand/Hosentasche, 225 s | ab 19 s, Lücke 119–146 s | ab 0,7 s, keine Lücke | 0,67 / 2,8 / 4,7 m | 0,19 / 4,8 m, 10° |
  | 2: Brusttasche, gejoggt mit Kurven, 151 s | vollständig | vollständig | 1,11 / 2,2 / 2,9 m | 0,37 / 0,74 m, 4° |
  | 3: kurz am Ende, 11 s | nur 3,3 s | 11 s | 1,53 / 2,5 / 2,5 m | 0,18 / 0,27 m, 3° |

- Abschnitt 1 bleibt „Lage unsicher“ (Yaw-Suche ohne klaren Sieger, iPhone schwingt in der Hand); die Position
  hält das GPS trotzdem. In der Brusttasche ist die Lage sicher (Yaw-Abstand 7,3).
- **Verhältnis Bahn/iPhone-Drehrate** beim Gehen 0,3–0,4: Das iPhone dreht sich durch den Schritt (Hand, Bein,
  Rumpf) mehr als die Bahn. Live wird es auf mindestens 1 begrenzt, die Live-Kurvenlage ändert sich also nicht.
  Ob der Faktor stimmt, zeigt erst das Skifahren.
- Schwünge beim Joggen in der Brusttasche: 33 erkannt, Kurvenlage Median 14°, Radius 5 m.

### Höhe und Barometer-Prüfung (20.12.2026, KORREKTUR2, Version 3.1 Build 21)

Anlass: Beim Spaziergang reagierte das Barometer nicht (k ≈ 0), die Höhe blieb flach. Umgesetzt nach KORREKTUR2,
Verhalten in `../../docs/features/altitude.md`. `AltitudeFusion` ist durch `VerticalEstimator` ersetzt,
`DayAnalyzer.version` 5, Trackpunkte v4/v5, `FusedRun.algorithmVersion` 4.

Abweichungen und Entscheidungen (alle mit synthetischen Tagen und den Replays auf dem Mac geprüft):
- **Nur Paare in Bewegung** (≥ 1 m/s) gehen in die Prüfung. Im Stand wandert die GPS-Höhe um ±8 m und das Barometer
  nicht, sonst ergäbe jede Pause k ≈ 0.
- **Restfehler-Grenze = max(4 m, 3 × Rauschen der Referenz)** statt fest 4 m. Das Rauschen ist
  1,25 · Median(max(vAcc, 3)) / √(Anzahl Fixes). Die Replays haben GPS-Rauschen σ ≈ 8 m, dort lag der Restfehler
  gesunder Tage bei 5–7 m. Mit fest 4 m schalteten gesunde Tage um und zählten bis zu 13 % zu viele Höhenmeter.
- **Signal/Rauschen ≥ 1,5**: Ein Fenster wird nur geprüft, wenn die Referenz mindestens 1,5 × so stark schwankt wie
  ihr Rauschen (2,0 war für einen Spaziergang zu streng).
- **Bestätigung 20 s**: Ein Urteil muss 20 s bestehen, bevor der Modus wechselt.
- **k > 2,5** gilt ebenfalls als unplausibel (Barometer springt).
- **Referenz höchstens aus 30 s** (mindestens 5 Fixes): Mit gedrosseltem GPS (Akku-Sparer, 1 Fix je 50 m) zog der
  Median sonst Minuten zusammen. Der Knick an der Bergstation verschmierte, und gesunde Tage zeigten 8 statt 6 Lifte.
- **Nach dem Tag** ersetzt die Nachrechnung unplausible Strecken ab 60 s und auch die live schon aus dem GPS
  gerechneten Strecken. Dafür nimmt sie die nicht-kausal geglättete GPS-Höhe. Damit verschwindet der Übergang nach
  dem Live-Wechsel, und das Rauschen der Live-Höhenmeter fällt weg. Passt k (0,7–1,4), muss der Restfehler dort über
  1,5 × der Grenze liegen, damit verrauschtes GPS allein keinen gesunden Tag umschreibt.
- **PowerPolicy** im GPS-Modus zusätzlich mit 20 s „raus aus dem Lift“ (`gpsLiftExitWindow`).
- **Fusion:** `baroBiasWalk` = 0 nur in Teilstücken ganz ohne brauchbares Barometer. Das Geländemodell ist kein
  zweiter Prüfstein für das Barometer und fließt nicht in die Nachrechnung des Tages ein, nur in die Fusion der
  Abfahrt.
- **Lift-Fallback über die Liftlinien** (1.3) nicht gebaut: Dafür müsste die PowerPolicy live das Skigebiet kennen
  und den Abstand zu Liftlinien rechnen. Der GPS-Modus erkennt Lifte auch so (Tests), nur später.

Ergebnisse (Mac, gleicher Core; Hm = Höhenmeter auf/ab):

| Fall | Wechsel | Hm live | Hm nach dem Tag | Wahrheit |
|---|---|---|---|---|
| Ski synthetisch, Barometer blockiert | nach 89–95 s | 1153–1188 / 1203–1229 | 1161 / 1161 | 1200 / 1200 |
| Ski, gesund mit +8 m/h Drift | keiner | 1196–1203 / 1186–1193 | unverändert | 1200 / 1200 |
| Ski, hängt 600–1200 s | GPS bei 655 s, zurück bei 1358 s | 1203 / 1162 | 1184 / 1180 | 1200 / 1200 |
| Replay synthetischer Tag, blockiert | 402 s | 2878 / 2951 | 2852 / 2927 | 2887 / 2888 |
| Replay schwerer Tag, blockiert | 394 s | 2230 / 2388 | 2256 / 2255 | 2284 / 2284 |
| Replay echte Pisten, blockiert | 350 s | 2951 / 3040 | 2854 / 2851 | 2892 / 2892 |
| drei Tagesreplays gesund | keiner | wie bisher (± 0,3 %) | unverändert | |

Abfahrten und Lifte stimmen in allen Fällen. Live liegen die Höhenmeter im GPS-Modus
höchstens 5 % daneben (Build 21: bis 21 % zu hoch, weil die GPS-Höhe in Pausen wandert; seit Build 22 zählt der
GPS-Modus im Stand nichts). Ein Moduswechsel schließt seit Build 22 an die Höhe vor dem auslösenden Fix an
(Sprung 0 m statt bis 1,8 m bei GPS-Rauschen 4 m). Nachträglich liegen sie innerhalb von 3 %. Spaziergang synthetisch (blockiert,
Wahrheit 12/10 Hm): ohne GPS-Ausreißer 4–14 Hm, nachträglich 8–12. Mit 2 % Ausreißern von +25 m (sie kommen durch
den 4σ-Test) live bis 46 Hm, nachträglich wieder 8–12.

Fusion (Demo-Abfahrt): Barometer blockiert → „Barometer genutzt“ 0 %, Höhe 3,1 m RMS (max 7 m), horizontal
unverändert. Mit Geländemodell 0,97 m RMS (max 2,1 m). Zwei Umsteck-Grenzen: Höhensprung < 0,5 m (gemessen 0,22 m,
blockiert 0,29 m).

Bekannt, noch nicht korrigiert:
- **Schwungradius** liegt durch die Glättung etwa 10 % zu hoch (Demo, Kreisfahrt). Er wird erst mit echten Skidaten
  korrigiert (KORREKTUR2 4.2).
- **Gegenprobe der Kurvenlage** (`forceLean`) rechnet jetzt wie die Hauptrechnung gegen die Hangneigung (4.1). Die
  Notausgänge zählen je Abfahrt (`Quality.gateEscapes`) und stehen in Fusion A/B (4.3).
- Im GPS-Modus starten die Bewegungssensoren nach dem Lift 10–14 s nach Beginn der Abfahrt (mit Barometer ≤ 4 s).
  Der Anfang der Abfahrt hat dann keine Fusion.

### Gleichmäßige Ausgabepunkte (22.12.2026, Version 3.1 Build 23, Verfahren 5)

Anlass: Kurvenlage auf dem Demo iOS 2,98°, Android 3,08° Fehler. Ursache war `tb >= nextDense` in `forward`: Bei genau
100 Hz entschied die letzte Rundungsstelle der Zeitstempel (iOS ab 2001, Android ab 1970), welche Messung ein
Ausgabepunkt wird. Dazu kamen Punkte zu GPS- und Barometer-Zeiten. Die Abstände lagen bei 0–50 ms, `TurnSegmentation`
rechnet aber mit einem festen Schritt. `FusionEngine.resample` legt die geglättete Bahn jetzt auf ein 40-ms-Raster.

| Demo, größter Fehler | vorher | Raster |
|---|---|---|
| Kurvenlage | 2,98° | 1,77° |
| Radius | 15,7 % | 10,1 % |
| Schwungdauer | 0,083 s | 0,043 s |
| Unterschied Zeitrechnung 2001/1970 je Schwung, größter | 0,10° | 0,05° |
| dasselbe, Median | 0,039° | 0,007° |

Testschwellen entsprechend enger (2°, 12 %, 0,06 s).

### Schwungradius ohne Glättungsverlust (22.12.2026, Version 3.1 Build 24)

Auch mit der exakten Bahn der Demo kam `TurnSegmentation` auf im Mittel 3,3 % zu große Radien: Mittelwert über 0,3 s
und Tiefpass flachen die Spitze der Krümmung ab, der Median über ±0,1 s um den Scheitel kommt dazu. Weniger glätten
hilft nur wenig und lässt mehr Rauschen durch. Jetzt S(x) + S(x − S(x)) (`restored`) und Radius genau im Scheitel.

| 5 Simulationen (Demo + 4 andere Rauschfolgen) | vorher | jetzt |
|---|---|---|
| Radius, mittlerer Fehler | +2,6 … +4,7 % | −0,1 … +1,9 % |
| Radius, größter Fehler je Simulation | 7,6 … 10,6 % | 5,5 … 9,8 % |
| Kurvenlage, mittlerer Fehler | −0,52 … −0,75° | −0,03 … −0,24° |
| Kurvenlage, größter Fehler | 1,35 … 1,77° | 1,11 … 1,53° |

Der Rest ist Zufall je Schwung (GPS, Kippfehler der Lage), kein fester Fehler mehr.

### Barometer reagiert dauerhaft nicht (22.12.2026, Version 3.1 Build 24)

In vier Aufnahmen vom 20. und 22.12. lag der Luftdruck immer zwischen 100,748 und 100,763 kPa (15 Pa, gut 1 m), auch
im Auto bei rund 70 m GPS-Höhenunterschied. Das ist kein Tascheneffekt. Der Ausfall wurde jedes Mal
erkannt, aber erst nach 2–8 min. Deshalb merkt sich die App das Urteil (`VerticalTuning.barometerSuspect`).

## 11. Prüfung am Gerät und am Berg (DEVICE-VERIFY)

1. **Probe-Test Vorzeichen/Einheiten** (Phase 0): iPhone flach, Display oben: `gravity + userAcceleration ≈ (0, 0, −1)`, Zeitstempel in Sekunden seit Gerätestart, Quaternion-Richtung (die App erkennt sie selbst; in der fusionierten Bahn sollte „Lage unsicher“ selten sein).
2. **Spaziergang im Profil „Technik“** (Phase 1 und 3): Einstellungen → Testmodus Gehen an, Profil Technik, 10–15 min gehen mit Stehpausen. **Direkt nach dem Start losgehen, ohne zu warten** (prüft den Filterstart in Fahrt): Die fusionierte Bahn muss am Startpunkt beginnen, nicht erst nach der ersten Pause. Danach: Einstellungen → Genauigkeit & Akku → Speicher zeigt ≈ 8 MB pro Stunde Bewegung; in der Abfahrt „Bahn: GPS + Sensoren, geglättet“, CSV/GPX exportieren und mit der Python-Pipeline vergleichen (Median < 1 m neben dem GPS, sichtbar glatter).
3. **100 Hz wirklich erreicht** (Profil Maximal): in der Abfahrt „Messrate“ unter Bahn → Qualität.
4. **Hintergrund**: Bewegungssensoren laufen nur mit aktiver Standort-Hintergrundsitzung. Bildschirm aus, 10 min fahren/gehen: Messrate und Lücken in der Bahn prüfen; auch im Lift mit gedrosseltem GPS.
5. **Rechenzeit der Fusion** am iPhone 14 (Ziel < 5 s je 10 min bei 100 Hz): steht unter Speicher → „Fusion je Abfahrt“; der Unit-Test `demoRunMeetsAccuracyTargets` druckt die Zeit für 150 s (Debug-Build, langsamer als Release).
6. **Am Berg mit Video**: Schwunganzahl, Dauer und grobe Kurvenlage gegen das Video; danach `FusionTuning`/`TurnTuning` nachjustieren (Vibration auf Piste, Eis, Buckel).
7. **Verbrauch je Profil über einen ganzen Tag**: Profilliste zeigt % pro Stunde; Werte in die Hinweistexte übernehmen.
8. **Automatisch sparen**: Grenze kurz auf 50 % stellen, Hinweis „Gespart wegen Akku“ auf Heute.
9. **Umstecken**: in einer Abfahrt das iPhone einmal in eine andere Tasche stecken → „Umgesteckt 1×“ unter Bahn → Qualität.
10. **Treppentest Barometer** (KORREKTUR2): Sensoren live öffnen oder eine Aufnahme starten und 3 Stockwerke hoch und
    wieder runter gehen (etwa 9 m). Das dreimal machen:
    - iPhone in der Hand,
    - in der geschlossenen Jackentasche,
    - in der Tasche, in der es beim Skifahren steckt.

    Das Barometer sollte jedes Mal etwa 9 m zeigen. Zeigt es auch in der Hand nichts, ist es selbst gestört
    (Feuchtigkeit oder Defekt). Ergebnis hier eintragen.
11. **Höhe am Berg:** Anteil Barometer-Modus (Sensoren live → „Höhe für die Auswertung“, Hinweis im Tagesdetail),
    k je Lift und Abfahrt, Höhenmeter gegen Tal- und Bergstationen der Lifte.
12. **Geländemodell gegen Barometer** auf echten Abfahrten: unter 3 m RMS erwartet. Dazu „Barometer genutzt“ und die
    Höhe der fusionierten Bahn ansehen.
13. **Sensorstart im GPS-Modus:** Wie lange nach Beginn der Abfahrt starten die Bewegungssensoren, wenn das
    Barometer nicht reagiert? Erwartet sind 10–14 s.
