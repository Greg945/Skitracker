# Skitag aufzeichnen (Tracking)

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Zeichnet einen Skitag im Hintergrund auf: Strecke, Höhenmeter, Höchsttempo, Zeit in Bewegung, Live-Werte.

## Verhalten
- Start von Hand auf **Heute** (Schieber „Skitag starten“), Stopp dort. Auto-Start/-Stopp siehe `power-automation.md`.
- Läuft im Hintergrund weiter, auch nach App-Neustart oder Absturz (Zustand wird wiederhergestellt).
- Filter für GPS-Punkte: Ausreißer, schlechte Genauigkeit, Sprünge; beim Start werden zu alte (gecachte) Punkte
  verworfen (`TrackingTuning.maxLocationAgeAtStart`).
- Höhe: Barometer-Höhe, Versatz über absolute Barometerhöhe bzw. GPS korrigiert; Höhenmeter mit Hysterese.
- Höchsttempo zählt erst nach 3 Messungen in Folge; Distanz über Doppler-Tempo integriert.
- Steht das GPS 20 s still und das Barometer ist ruhig, werden Stand-Punkte gesetzt (für gedrosseltes GPS).
- Modus **Skifahren** oder **Testmodus Gehen** (eigene Schwellwerte, Gehen-Tage zählen nicht in die Statistik).
- Rohdaten können zusätzlich als `.skireplay` gespeichert werden (Schalter im Testmodus, Standard an).
- Alle Schwellwerte in `TrackingTuning`. Kein Netz während der Aufzeichnung.

## Referenz-Code
- iOS: `Core/Tracking/TrackingEngine.swift`, `Filters.swift`, `TrackingTuning.swift`, `TrackingMode.swift`,
  `Services/TrackingService.swift`, `Infrastructure/LiveSensors/`, `Infrastructure/Persistence/`
- Android: –

## Plattform-Unterschiede
- Android: Aufzeichnung als Vordergrunddienst mit dauerhafter Mitteilung (Pflicht für Hintergrund-Standort).
- Android-Geräte ohne Barometer: nur GPS-Höhe, Hysterese entsprechend größer.

## Tests
Golden-Test mit den drei Ischgl-Replays: Distanz, Höhe, Höchsttempo im Toleranzbereich.
