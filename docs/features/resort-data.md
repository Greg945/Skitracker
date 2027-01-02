# Skigebiets-Daten (Ischgl)

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 0.2

## Was es tut
Liefert Pisten, Lifte, Basiskarte, Gelände und Pistenplan der Silvretta Arena offline mit der App.

## Verhalten
- Daten sind Daten, kein Code: Paket unter `Resources/Resorts/<id>/` (Format in `docs/formats.md`).
- Pisten/Lifte aus OpenStreetMap über OpenSkiMap (526 Pisten, 47 Lifte). Pflichthinweis in der App:
  „Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap“ (Einstellungen → Quellen und Lizenzen).
- Hütten, WCs und Pistenrettung (seit iOS 4.1) aus OpenStreetMap, höchstens 60 m neben Piste oder Lift, keine Orte im Tal.
- Teilgebiete (z. B. Samnaun) über `regions` in `resort.json`, erkannt am Buchstaben der Liftnummer.
- Pistenplan-Bild nur für private Nutzung (vor einer Veröffentlichung entfernen).
- Vorerst nur Ischgl.

## Referenz-Code
- iOS: `ios/Tools/fetch_resort.py`, `ios/Tools/make_hillshade.py`, `ios/Tools/fetch_pois.py`, `ios/Tools/fetch_pistenplan.sh`, `Infrastructure/ResortData/ResortLoader.swift`,
  `Core/Domain/Resort.swift`, `ResortElements.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/resort/`, `app/.../infrastructure/AppAssets.kt`

## Plattform-Unterschiede
Keine. Android bindet die Dateien direkt aus `ios/Skitracker/Resources` als Assets ein (`assets.srcDirs`), es gibt
also nur eine Kopie im Repo.
