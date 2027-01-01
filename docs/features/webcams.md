# Webcams

**Stand:** iOS ✅ seit 5.08 · Android ✅ seit 5.08

## Was es tut
Zeigt auf einen Blick, welche Kameras es im Skigebiet gibt, und öffnet sie im Browser. So sieht man vor dem Losfahren Nebel, Schnee und Andrang.

## Verhalten
- Berg → Übersicht → Zeile „Webcams“. Die Zeile fehlt, wenn das Skigebiets-Paket keine Kameras hat.
- Liste mit Name, Höhe und Art (360°-Rundblick, Live-Video, Standbild), höchste zuerst.
- Antippen öffnet die Seite der Kamera auf ischgl.com im Browser. Die App selbst lädt kein Bild und fragt nichts ab.
- Die Liste liegt in der App und ist auch ohne Netz da, die Kameras brauchen Internet.
- Daten: `ischgl.webcams.json` (Format in [`../formats.md`](../formats.md)), von Hand von der Webcam-Seite auf ischgl.com übernommen (1.1.2027).

## Referenz-Code
- iOS: `Core/Domain/ResortWebcam.swift`, `Features/Mountain/WebcamsView.swift`, `ResortLoader.webcams(_:)`
- Android: `core/.../core/domain/ResortWebcam.kt`, `app/.../features/mountain/WebcamsScreen.kt`, `AppAssets.webcams(id)`

## Plattform-Unterschiede
Keine.

## Tests
`ResortWebcamTests` / Android `ResortWebcamTest` (Datei lesbar, jede Kamera einmal, Adressen sicher).
