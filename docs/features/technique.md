# Technik-Analyse (Schwünge, Aufkanten, Sprünge)

**Stand:** iOS ✅ seit 1.3, Live-Kurvenlage mit Radius seit 2.2, angeglichen an die Fusion seit 2.7 · Android ✅ seit 0.3 (Build 6)

## Was es tut
Schätzt Fahrstil aus GPS und (optional) Bewegungssensoren, auch live auf Heute.

## Verhalten
- Aus GPS: Schwünge (alle 4 m abgetastet, Falllinie über 80 m geglättet, Seitenwechsel mit 2 m Hysterese),
  Stil, Rhythmus, Spurbreite. Nur Schätzung bei 1 Hz.
- Mit Bewegungssensoren (Schalter „Technik-Analyse“, eigener Abschnitt in den Einstellungen): 25 Hz → 1 Hz
  verdichtet; Drehrate um die Senkrechte, Links/Rechts-Wechsel, G-Kraft, Flugzeit.
  Aufkantwinkel tan φ = v·ω/g, Carving-Anteil, Sprünge. Sensoren pausieren außerhalb von Abfahrten.
- **Sprünge** (neu seit 4.85, `JumpDetector`): Der gleitende Median der Gesamtbeschleunigung (0,1 s) liegt mindestens 0,25 s und höchstens 4 s
  unter 0,6 g, im Mittel unter 0,45 g und mindestens einmal unter 0,35 g; innerhalb von 0,4 s danach folgt eine Landung mit mindestens 1,4 g. Vorher musste
  jeder einzelne Messwert unter 0,35 g liegen, damit wurde in echten Aufnahmen nichts erkannt (in der Tasche ist es nie ganz schwerelos). Kürzer als 0,25 s
  geht nicht: Laufschritte haben bis 0,24 s. Schon gespeicherte Tage werden nicht neu gerechnet. Im Profil „Akku-Sparer“ sind die Sensoren aus, also keine Sprünge;
  die Seite der Abfahrt sagt das. Der Skitag zeigt die drei längsten Sprünge mit ihrer Abfahrt (seit 4.85), ohne Sprünge steht dort nichts.
- Kurvenlage live (seit 2.2): Drehrate und Tempo zum **selben Zeitpunkt** (Doppler-Tempo zwischen zwei GPS-Punkten
  interpoliert), tan φ = v·ω/g, dazu Kurvenradius r = v/|ω| (nur in einem plausiblen Bereich, sonst leer) und die
  mittlere Drehrate. Gespeichert je Trackpunkt (Format v3, siehe `../formats.md`).
- Angleichung (seit 2.7): Der Oberkörper dreht in Kurven nur teilweise mit, die Drehrate des Handys ist also zu
  klein (Kurvenlage zu klein, Radius zu groß). Nach jeder fusionierten Abfahrt kommt das Verhältnis Bahn/Handy
  dazu; live zählt die Drehrate × Median dieser Verhältnisse des Tages (Startwert 1, Grenzen 1–4,
  `MotionTuning.minBodyTurnRatio`/`maxBodyTurnRatio`). Ohne Fusion (Profil „Ausgewogen“) bleibt es bei 1.
  Auf Heute steht „Schätzung (live)“, nach der Angleichung mit Faktor („angeglichen ×2,5“). In der Abfahrt gelten
  die Schwünge aus der fusionierten Bahn („maßgeblich“); der Live-Abschnitt heißt dann „Technik live (Schätzung)“.
- Genaue Schwünge aus der fusionierten Bahn: siehe [Sensorfusion](sensor-fusion.md).
- Live-Karte auf Heute: Neigungszeiger, Radius, G-Kraft, Tageswerte, Sprung-Abzeichen mit Haptik.

## Referenz-Code
- iOS: `Core/Analysis/TurnAnalysis.swift`, `MotionTechnique.swift`, `LiveTechnique.swift`,
  `Core/Sensors/MotionFeatures.swift`, `Features/Today/LiveTechniqueCard.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/analysis/Technique.kt`, `core/.../core/sensors/MotionFeatures.kt`, `app/.../features/today/LiveCards.kt`

## Plattform-Unterschiede
Android: Beschleunigung (`TYPE_LINEAR_ACCELERATION`, `TYPE_GRAVITY`) und Gyroskop über `SensorManager`, umgerechnet auf
die iOS-Konvention (g, Vorzeichen), damit Schwellwerte und Replays gleich bleiben. Braucht `HIGH_SAMPLING_RATE_SENSORS`.

## Tests
Replay `ischgl_technique_demo` (mit Bewegungsdaten); iOS `ios/SkitrackerTests/Analysis/LiveLeanTests.swift`
(Kreis mit 35 % Rumpfdrehung: nach Angleichung ± 5°), `FusionTests.liveLeanMatchesTruthAfterCorrection`
(Fusions-Demo: je Schwung im Mittel ≤ 4° statt 26° daneben), `JumpDetectorTests` und Android `JumpDetectorTest` (unruhiger Flug, Ausreißer, Laufen, Rütteln, bei 25/50/100 Hz), `DayJumpsTest`.
