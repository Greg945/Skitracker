# Skitage aus anderer App übernehmen (GPX)

**Stand:** iOS ✅ seit 4.77 · Android ✅ seit 4.77

## Was es tut
Holt früher mit einer anderen App aufgezeichnete Skitage in Verlauf, Rekorde und Pisten-Fortschritt.

## Verhalten
- Einstellungen → Deine Skitage sichern → „Skitage aus anderer App (GPX)“, mehrere Dateien auf einmal. Alles auf dem Handy, ohne Netz. Nicht während einer
  Aufzeichnung.
- Die Punkte laufen durch dieselbe Kette wie eine Aufzeichnung (Filter, Erkennung, Pisten). Nach über 5 h ohne Punkt beginnt ein neuer Tag.
- Gibt es zu dieser Zeit schon einen Skitag, bleibt er, und der Tag aus der Datei wird ausgelassen. Ebenso Tage ohne Abfahrt.
- Uhrzeit und Höhe müssen in der Datei stehen, sonst sagt ein Text, was fehlt.
- **Tempo** ist in GPX nicht einheitlich: Es gilt nur, wenn es zu den Orten passt (Verhältnis im Median 0,8 bis 1,4 = m/s, 2,9 bis 4,6 = km/h). Sonst kommt es
  aus den Orten; die Spitze ist dann etwas zu niedrig, vor allem bei wenigen Punkten.
- Ohne Angabe gelten 10 m Genauigkeit. Schwünge und Sprünge gibt es nicht, dafür fehlen die Bewegungsdaten.
- Karte und Pistennamen nur in den Skigebieten der App (Ischgl/Samnaun).

## Referenz-Code
- iOS: `Core/Analysis/GPXImport.swift` (Datei lesen), `Services/GPXImportService.swift`
- Android: `core/analysis/GpxImport.kt`, `core/store/GpxImportService.kt`

## Plattform-Unterschiede
Keine. Android: Eintrag unter „Backup“ in den Einstellungen.

## Tests
`GPXImportTests` (iOS), `GpxImportTest` (Android)
