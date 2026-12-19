# Technik-Analyse (Schwünge, Aufkanten, Sprünge)

**Stand:** iOS ✅ seit 1.3, Live-Kurvenlage mit Radius seit 2.2 · Android 🟡 (ohne zeitgleiche Kurvenlage)

## Was es tut
Schätzt Fahrstil aus GPS und (optional) Bewegungssensoren, auch live auf Heute.

## Verhalten
- Aus GPS: Schwünge (alle 4 m abgetastet, Falllinie über 80 m geglättet, Seitenwechsel mit 2 m Hysterese),
  Stil, Rhythmus, Spurbreite. Nur Schätzung bei 1 Hz.
- Mit Bewegungssensoren (Schalter „Technik-Analyse“, eigener Abschnitt in den Einstellungen): 25 Hz → 1 Hz
  verdichtet; Drehrate um die Senkrechte, Links/Rechts-Wechsel, G-Kraft, Flugzeit (freier Fall < 0,35 g).
  Aufkantwinkel tan φ = v·ω/g, Carving-Anteil, Sprünge. Sensoren pausieren außerhalb von Abfahrten.
- Kurvenlage live (seit 2.2): Drehrate und Tempo zum **selben Zeitpunkt** (Doppler-Tempo zwischen zwei GPS-Punkten
  interpoliert), tan φ = v·ω/g, dazu Kurvenradius r = v/|ω| (nur in einem plausiblen Bereich, sonst leer) und die
  mittlere Drehrate. Gespeichert je Trackpunkt (Format v3, siehe `../formats.md`).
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
Replay `ischgl_technique_demo` (mit Bewegungsdaten); iOS `ios/SkitrackerTests/Analysis/LiveLeanTests.swift`.
