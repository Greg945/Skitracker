# Technik-Analyse (Schwünge, Aufkanten, Sprünge)

**Stand:** iOS ✅ seit 1.3 · Android ⏳

## Was es tut
Schätzt Fahrstil aus GPS und (optional) Bewegungssensoren, auch live auf Heute.

## Verhalten
- Aus GPS: Schwünge (alle 4 m abgetastet, Falllinie über 80 m geglättet, Seitenwechsel mit 2 m Hysterese),
  Stil, Rhythmus, Spurbreite. Nur Schätzung bei 1 Hz.
- Mit Bewegungssensoren (Schalter „Technik-Analyse“, eigener Abschnitt in den Einstellungen): 25 Hz → 1 Hz
  verdichtet; Drehrate um die Senkrechte, Links/Rechts-Wechsel, G-Kraft, Flugzeit (freier Fall < 0,35 g).
  Aufkantwinkel tan φ = v·ω/g, Carving-Anteil, Sprünge. Sensoren pausieren außerhalb von Abfahrten.
- Live-Karte auf Heute: Neigungszeiger, G-Kraft, Tageswerte, Sprung-Abzeichen mit Haptik.

## Referenz-Code
- iOS: `Core/Analysis/TurnAnalysis.swift`, `MotionTechnique.swift`, `LiveTechnique.swift`,
  `Core/Sensors/MotionFeatures.swift`, `Features/Today/LiveTechniqueCard.swift`
- Android: –

## Tests
Replay `ischgl_technique_demo` (mit Bewegungsdaten).
