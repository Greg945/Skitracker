# Pisten und Lifte zuordnen (Map-Matching)

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2

## Was es tut
Ordnet jede Abfahrt den gefahrenen Pisten und jede Liftfahrt dem Lift zu.

## Verhalten
- HMM/Viterbi über einen räumlichen Index der Pisten- und Liftlinien.
- Schlüssel `groupKey`: `piste:<ref>`, `lift:<ref>`; Sektionen (z. B. Silvrettabahn I/II) teilen den Schlüssel.
- Teil von `DayAnalyzer` (versioniert, Cache wird bei neuer Version neu berechnet).

## Referenz-Code
- iOS: `Core/Matching/MapMatcher.swift`, `Core/Tracking/DayAnalyzer.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/matching/`

## Tests
`ischgl_real_day` fährt echte Pisten: Zuordnung muss die gefahrenen Pisten/Lifte treffen.
