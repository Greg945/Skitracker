# Skigebiets-Daten (Ischgl)

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Liefert Pisten, Lifte, Basiskarte, Gelände und Pistenplan der Silvretta Arena offline mit der App.

## Verhalten
- Daten sind Daten, kein Code: Paket unter `Resources/Resorts/<id>/` (Format in `docs/formats.md`).
- Pisten/Lifte aus OpenStreetMap über OpenSkiMap (526 Pisten, 47 Lifte). Pflichthinweis in der App:
  „Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap“.
- Teilgebiete (z. B. Samnaun) über `regions` in `resort.json`, erkannt am Buchstaben der Liftnummer.
- Pistenplan-Bild nur für private Nutzung (vor einer Veröffentlichung entfernen).
- Vorerst nur Ischgl.

## Referenz-Code
- iOS: `ios/Tools/fetch_resort.py`, `ios/Tools/fetch_pistenplan.sh`, `Infrastructure/ResortData/ResortLoader.swift`,
  `Core/Domain/Resort.swift`, `ResortElements.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/resort/`, `app/.../infrastructure/AppAssets.kt`

## Plattform-Unterschiede
Keine. Android bindet die Dateien direkt aus `ios/Skitracker/Resources` als Assets ein (`assets.srcDirs`), es gibt
also nur eine Kopie im Repo.
