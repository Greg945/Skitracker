# Fotos am Skitag

**Stand:** iOS ✅ seit 5.08 · Android ✅ seit 5.08

## Was es tut
Ein paar Fotos zum Skitag legen. Bewusst klein gehalten (Gregs Wunsch vom 1.1.2027): Ohne Fotos ist davon nichts zu sehen außer den Knöpfen.

## Verhalten
- **Während der Aufnahme:** Heute → Kartenmenü → Kamera-Knopf. Öffnet die Kamera des Systems, das Foto liegt danach beim laufenden Tag.
- **Danach:** Skitag öffnen → Menü → „Fotos hinzufügen“, Auswahl aus der Mediathek. Die App sieht nur die gewählten Bilder.
- **Anzeige:** eine schmale Reihe kleiner Bilder im Skitag und im Rückblick nach „Skitag beenden“, nur wenn es Fotos gibt. Antippen zeigt sie groß, mit Uhrzeit und,
  wenn die Aufnahmezeit in eine Fahrt fällt, mit Piste oder Lift. Dort lassen sie sich einzeln löschen.
- Reihenfolge nach Aufnahmezeit aus dem Bild; fehlt sie, gilt der Beginn des Skitags (bei der Kamera der Moment des Auslösens).
- Höchstens **30 Fotos je Tag**, verkleinert auf 1920 Pixel an der langen Seite (rund 0,5 MB je Foto).
- Sie liegen nur auf diesem Handy: kein Versand an Freunde, **nicht im Backup**. Kamera-Fotos kommen nicht in die Mediathek.
- Wird der Skitag gelöscht, verschwinden seine Fotos mit. Die Rückfrage sagt das. Die Originale in der Mediathek bleiben.
- Ohne Kamera-Erlaubnis erklärt ein Hinweis, wo man sie einschaltet.

## Referenz-Code
- iOS: `Services/DayPhotoStore.swift`, `Features/History/DayPhotoViews.swift`
- Android: `core/.../core/store/DayPhotos.kt`, `app/.../features/history/DayPhotoViews.kt`

## Plattform-Unterschiede
Nur der Speicherort: iOS `Application Support/DayPhotos/<Tag>/`, Android `days/<Tag>/photos/`.

## Tests
`DayPhotoStoreTests` / Android `DayPhotosTest`.
