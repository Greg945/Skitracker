# Abfahrten und Liftfahrten erkennen

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Teilt den Tag in Abfahrten, Liftfahrten, Anstehen, Pausen und Gehen.

## Verhalten
- Rohart je Punkt aus Tempo und Steigrate (Barometer), dann Nachbearbeitung: Kleinstabschnitte entfernen,
  Stopps/Ziehwege unter 2 min überbrücken, Phantom-Abfahrten und Mini-Lifte umdeuten,
  Pause direkt vor einem Lift = Anstehen (außer > 20 min).
- Deterministisch, versioniert (`SegmentDetector.version`); bei neuer Version wird aus den Punkten neu berechnet.
- Ergebnis wird am Tag zwischengespeichert, nicht im Backup.
- Live-Zähler und „Im Lift / Auf der Piste“ auf Heute; Tagesablauf-Band im Tagesdetail.

## Referenz-Code
- iOS: `Core/Tracking/SegmentDetector.swift`, `Segment.swift`, `DayAnalyzer.swift`, `Core/Domain/SegmentKind.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/`

## Tests
Alle Replays: Anzahl Abfahrten/Liftfahrten exakt, Grenzen < 30 s Abweichung, auch mit gedrosseltem GPS.
