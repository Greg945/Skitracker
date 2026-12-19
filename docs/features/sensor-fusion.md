# Sensorfusion und Schwung-Analyse

**Stand:** iOS ✅ seit 2.3 (Build 12), Schwünge seit 2.4, Hangneigung seit 2.6 · Android ⏳

## Was es tut
Rechnet nach einer Abfahrt GPS, Beschleunigung, Gyroskop und Barometer zu einer genauen, geglätteten Bahn
zusammen (25 Werte pro Sekunde). Daraus kommen die Schwünge mit Kurvenlage, Radius, Dauer und Hangneigung.

## Verhalten
- Läuft nur, wenn Bewegungs-Rohdaten vorliegen (Profile **Technik** und **Maximal** oder ein eigener Plan mit
  Rohdaten, siehe [Akku-Profile](power-automation.md)). Sonst zeigt die Abfahrt „Nur GPS“ mit „keine Rohdaten“.
- Wann gerechnet wird (Einstellung im Plan): nach jeder Abfahrt (im Lift), am Tagesende, beim Öffnen einer Abfahrt
  oder von Hand („Neu berechnen“). Nie bei starker Erwärmung des Geräts. Die Aufzeichnung läuft unberührt weiter.
- Verfahren: Fehlerzustands-Kalman-Filter mit 16 Zuständen (Position, Tempo, Lage, Sensor-Bias, Barometer-Bias),
  Lage aus der Geräte-Lage („Apple-Lage“, Standard) oder dem Gyroskop. Die Richtung, in der das Handy in der
  Tasche steckt, wird aus 12 Hypothesen gesucht; ist sie nicht eindeutig (Abstand < 4), heißt es „Lage unsicher“.
  GPS-Ausreißer werden per χ²-Test abgelehnt; nach 5 Ablehnungen in Folge wird ein dauerhafter Sprung trotzdem
  angenommen. Stillstand (ZUPT/ZARU) stützt Tempo und Drehrate. Danach vorwärts wie rückwärts geglättet (RTS).
  Umstecken des Handys mitten in der Fahrt wird erkannt und getrennt gerechnet. Schwellwerte: `FusionTuning`.
- Ergebnis je Abfahrt gespeichert (auch im Backup), Export als CSV oder GPX im Abfahrtsdetail.
- Abfahrtsdetail, Abschnitt „Bahn“: Quelle („GPS + Sensoren, geglättet“ bzw. „Nur GPS“), Qualität
  (GPS angenommen/abgelehnt, Genauigkeit 1 σ, Messrate, Umstecken).
- Karte der Abfahrt: Umschalter **Tempo | Kurvenlage**; Kurvenlage-Skala 0–60°, markiert die stärkste Kurvenlage.
- Schwünge aus der Krümmung der fusionierten Bahn (nicht aus der Drehrate des Rumpfs): Tempo-Vektor über 0,3 s
  gemittelt, Tiefpass 1,5 Hz vorwärts/rückwärts, Seitenwechsel mit Hysterese 0,15. Ein Schwung zählt ab 0,4 s
  Dauer, 3 m/s Tempo und 10° Kurvenlage. Kurvenlage und Radius am Scheitel (± 0,1 s), „stark aufgekantet“ ab 35°,
  Gegenprobe der Kurvenlage aus der Seitenkraft. Kurz/lang: Radius < 12 m und Dauer < 1,6 s bzw. > 25 m oder > 3 s.
  Anzeige: Anzahl (links/rechts), Stil, Rhythmus, Anteil stark aufgekantet, Ø Radius, Ø Dauer, Ø Hang (Gelände),
  Vergleich links/rechts, Kurvenlage-Diagramm. Schwellwerte: `TurnTuning`.
- Hangneigung am Scheitel aus dem eingebauten Höhenmodell (`<id>.terrain.pmtiles`, offline, ± 1 m an den
  Liftstationen geprüft).

## Referenz-Code
- iOS: `ios/Skitracker/Core/Fusion/` (`Eskf.swift`, `FusionEngine.swift`, `FusionTypes.swift`, `FusedRunCodec.swift`),
  `Core/Analysis/TurnSegmentation.swift`, `Core/Analysis/TrackExport.swift`, `Core/Geo/LocalFrame.swift`,
  `Core/Geo/ElevationModel.swift`, `Infrastructure/Terrain/TerrainTiles.swift`, `Services/FusionService.swift`,
  `Features/Analysis/FusionSection.swift`, `TurnViews.swift`. Verfahren und Abweichungen: `ios/Docs/FUSION_PLAN.md`.
  Python-Referenz (nur zum Lesen): `ios/Tools/reference_pipeline/`.
- Android: –

## Plattform-Unterschiede
- Die Lage liefert auf iOS `CMDeviceMotion` (Referenz „xArbitraryZVertical“). Android bräuchte den Rotationsvektor
  (`TYPE_GAME_ROTATION_VECTOR`) und muss ihn auf dieselbe Konvention umrechnen, damit Replays gleich rechnen.
- Die Rechnung ist reine Logik (keine Frameworks) und lässt sich 1:1 portieren; Ergebnisse auf dem Fusions-Demo
  müssen auf beiden Plattformen in den Toleranzen unten liegen.

## Tests
- Replay `ischgl_fusion_demo` (+ `.skimotion`, erzeugt mit `ios/Tools/imu_sim.py`, mit Wahrheit `truthPose`/`truthTurn`):
  horizontal ≤ 3 m RMS (erreicht 2,1 m), max ≤ 5 m, 10-s-GPS-Ausfall ≤ 3 m, Tempo ≤ 0,2 m/s RMS, Roll/Nick ≤ 2°,
  Gier ≤ 5°; 52/52 Schwünge, Dauer ± 0,1 s, Radius −4 … +13 %, Kurvenlage ± 3°.
- iOS: `ios/SkitrackerTests/Fusion/FusionTests.swift`, `TurnSegmentationTests.swift`, `TerrainTests.swift`,
  UI-Test `testFusionDemoReplay`.
