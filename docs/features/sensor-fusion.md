# Sensorfusion und Schwung-Analyse

**Stand:** iOS ✅ seit 2.3 (Build 12), Schwünge seit 2.4, Hangneigung seit 2.6, Start in Fahrt und IMU-Gegenprobe seit 2.7, Barometer-Prüfung und Geländemodell seit 3.1 · Android ✅ seit 0.3 (Build 9; A/B-Vergleich nur in der Logik, ohne eigene Ansicht)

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
  Umstecken des Handys mitten in der Fahrt wird erkannt und getrennt gerechnet; ein Stück unter 20 s (z. B. kurz in der Hand, dann in die Tasche) wird mit dem Nachbarstück gerechnet, es fehlt also keine Bahn. Schwellwerte: `FusionTuning`.
- Ausgabe in festem Raster (seit 3.1 Build 23, Verfahren 5): genau alle 40 ms ab dem ersten Punkt eines Teilstücks,
  zwischen den geglätteten Punkten interpoliert (Ort kubisch mit den Geschwindigkeiten, sonst linear). Vorher lagen
  sie 0–50 ms auseinander, die Schwunganalyse rechnet aber mit festem Schritt. Gespeicherte Bahnen werden aus den
  Rohdaten neu gerechnet.
- Start (seit 2.7): im Stillstand nur, wenn auch GPS steht (< 1 m/s) und der Stillstand höchstens 2 s nach Beginn
  der Daten liegt; dann v = 0. Sonst beginnen die Daten in Fahrt (Sessellift: Handy ruhig, aber 3 m/s; Sensoren erst
  beim Losfahren; Teilstück nach dem Umstecken): Starttempo aus dem nächsten GPS-Fix mit Tempo (höchstens 3 s
  entfernt, senkrecht 0 ± 1 m/s), Startposition aus dem nächsten Fix, fortgeschrieben. Auch die GPS-Geschwindigkeit
  hat den Notausgang nach 5 Ablehnungen.
- Höhe (seit 3.1, [Höhe und Barometer-Prüfung](altitude.md)): Das Barometer geht nur in die Rechnung ein, wo es
  zum GPS passt (dieselbe Prüfung wie nach dem Tag, nur Fixes in Bewegung). Ohne brauchbares Barometer in einem
  Teilstück wandert der Barometer-Bias nicht. GPS senkrecht mit σ = max(vAcc, 3 m) · √2. Auf der Abfahrt stützt
  das Geländemodell die Höhe: Gelände + 1 m, σ = 3 m + 3 m · tan(Neigung), mit χ²-Test, nur innerhalb der Abfahrt.
  Teilstücke nach dem Umstecken übernehmen Höhe, Tempo und Barometer-Bias des vorigen Stücks (σ 0,5): kein
  Höhensprung an der Grenze. Das erste Stück startet in der Höhe beim Median der GPS-Höhen der ersten 10 s.
- Je Abfahrt entsteht das Verhältnis Drehrate der Bahn / Drehrate des Handys (wie stark der Oberkörper mitdreht);
  es gleicht die Live-Kurvenlage für den Rest des Tages an (siehe [Technik-Analyse](technique.md)).
- Entwickler: Einstellungen → Entwickler → **Fusion A/B** rechnet eine echte Abfahrt mit Apple-Lage (A) und
  Gyroskop (B) und zeigt den Unterschied (Abstand der Bahnen in m, Neigung und Gier in °), beide als CSV.
- Ergebnis je Abfahrt gespeichert (auch im Backup), Export als CSV oder GPX im Abfahrtsdetail.
- Abfahrtsdetail, Abschnitt „Bahn“: Quelle („GPS + Sensoren, geglättet“ bzw. „Nur GPS“), Qualität
  (GPS angenommen/abgelehnt, Genauigkeit 1 σ, Messrate, Umstecken, Barometer genutzt in %, rot unter 50 %).
  „Umgesteckt“ zählt nur die Grenzen, die nach dem Zusammenlegen kurzer Stücke übrig bleiben; die erkannten
  Lagewechsel stehen getrennt (`detectedRepositions`). Fusion A/B zeigt zusätzlich die Notausgänge (A | B).
- Karte der Abfahrt: Umschalter **Tempo | Kurvenlage**; Kurvenlage-Skala 0–60°, markiert die stärkste Kurvenlage.
- Schwünge aus der Krümmung der fusionierten Bahn (nicht aus der Drehrate des Rumpfs): Tempo-Vektor über 0,3 s
  gemittelt, Tiefpass 1,5 Hz vorwärts/rückwärts, Seitenwechsel mit Hysterese 0,15. Ein Schwung zählt ab 0,4 s
  Dauer, 3 m/s Tempo und 10° Kurvenlage. Kurvenlage und Radius am Scheitel (± 0,1 s), „stark aufgekantet“ ab 35°,
  Gegenprobe der Kurvenlage aus der Querkraft der Bewegungssensoren (seit 2.7, sonst aus der Bahn; seit 3.1 wie die
  Hauptrechnung gegen die Hangneigung); weicht sie
  > 10° ab, ist der Schwung „unsicher“. Mit Höhenmodell Kurvenlage gegen die Hangneigung: atan(v·ω / (g·cos θ)).
  Nach einem Halt beginnt der erste Schwung frühestens beim Losfahren (≥ 3 m/s). Kurz/lang: Radius < 12 m und Dauer < 1,6 s bzw. > 25 m oder > 3 s.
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
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/fusion/`, `core/.../core/session/FusionService.kt`, `core/.../core/analysis/Turn*.kt`, `app/.../features/analysis/FusionViews.kt`, Rohdaten in `app/.../infrastructure/LiveSensors.kt`

## Plattform-Unterschiede
- Die Lage liefert auf iOS `CMDeviceMotion` (Referenz „xArbitraryZVertical“). Android nimmt den Rotationsvektor
  (`TYPE_GAME_ROTATION_VECTOR`) und rechnet ihn auf dieselbe Konvention um, damit Replays gleich rechnen.
- iOS zählt die Zeit ab 2001, Android ab 1970; die Zeitstempel runden deshalb in der letzten Stelle anders. Bis
  Verfahren 4 entschied das, welche IMU-Messung ein Ausgabepunkt wurde (Kurvenlage iOS 2,98°, Android 3,08° Fehler).
  Seit dem gleichmäßigen Raster (Verfahren 5) macht die Zeitrechnung je Schwung im Median
  0,007° und höchstens 0,05° aus (vorher 0,039° und 0,10°).
- Der A/B-Vergleich der Varianten (`FusionCompare`) ist auf Android nur als Logik da (`FusionComparison.kt`), ohne Ansicht.
- Die Rechnung ist reine Logik (keine Frameworks) und lässt sich 1:1 portieren; Ergebnisse auf dem Fusions-Demo
  müssen auf beiden Plattformen in den Toleranzen unten liegen.

## Tests
- Replay `ischgl_fusion_demo` (+ `.skimotion`, erzeugt mit `ios/Tools/imu_sim.py`, mit Wahrheit `truthPose`/`truthTurn`):
  horizontal ≤ 3 m RMS (erreicht 2,1 m), max ≤ 5 m, 10-s-GPS-Ausfall ≤ 3 m, Tempo ≤ 0,2 m/s RMS, Roll/Nick ≤ 3,5°
  (Simulation mit Kippfehler der Apple-Lage in Kurven, erreicht 3,0°), Gier ≤ 5°; 52/52 Schwünge, Dauer ± 0,06 s,
  Radius ± 12 %, Kurvenlage ± 2° (seit Verfahren 5; erreicht 0,043 s, 9,8 %, 1,4°).
  Im Mittel Radius +1,9 %, Kurvenlage −0,24° (iOS seit 3.1 Build 24, Android seit 0.5 Build 21, davor +4,7 % und −0,75°): Der
  Verlust durch die Glättung wird zurückgerechnet, der Radius gilt genau im Scheitel statt als Median über ±0,1 s.
- Dieselben Schwellen, wenn die IMU-Daten erst in Fahrt beginnen (5 m/s), nach einem Sessellift (Replay
  `ischgl_fusion_lift`, 50 Hz, Lift mit ruhigem Handy direkt in die Abfahrt) und im Teilstück nach dem Umstecken;
  in den ersten 5 s jeweils ≤ 5 m.
- iOS: `ios/SkitrackerTests/Fusion/FusionTests.swift`, `TurnSegmentationTests.swift`, `TerrainTests.swift`,
  UI-Test `testFusionDemoReplay`; Halt mitten im Schwung in `TurnSegmentationTests.firstTurnAfterAHaltStartsWhenMoving`.
