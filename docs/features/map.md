# Karte und Pistenplan

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Interaktive Offline-Karte mit Pisten, Liften, Gelände, eigenem Track und Standort; zusätzlich der offizielle Pistenplan.

## Verhalten
- MapLibre mit lokalem Stil: Basiskarte und Gelände als PMTiles, Glyphen im Paket, kein Netzabruf.
  Grobe Weltkarte (`world` z0–5, `alps` z6–7); optional Online-Details außerhalb (OpenFreeMap, Einstellungen → Karte).
- Pisten in ihrer Farbe (schwarze Pisten mit hellem Rand), Lifte rosa.
- Standort mit Blickrichtung; Knopf schaltet aus / folgen / mitdrehen.
- Alle Karten verschieb- und zoombar, auch in Listen (Liste scrollt außerhalb der Karte).
- Antippen einer Piste/eines Lifts öffnet das Detailblatt (`element-detail.md`); Treffer per Abstand zur Linie
  (Radius 22 pt, Lift gewinnt bei ähnlichem Abstand).
- Pistenplan: zoombares Bild mit eigenem Standort (Thin-Plate-Spline über Passpunkte) und Kompass.
- Seit iOS 4.0 liegen Karte und Pistenplan zusammen auf **Heute** (Umschalter oben links). Seit iOS 4.2 hat die
  Sonne wieder ihren eigenen Knopf (`sun.md`); ein Knopf wählt, welcher Skitag auf der Karte liegt. Geschlossene Pisten und Lifte sind auf der Karte blass (`resort-status.md`).
- Sonnige Pisten sind auf Karte und Pistenplan markiert (`sun.md`); auf dem Pistenplan öffnet Antippen einer
  Pistennummer das Detailblatt (Fangradius 30 pt).
- **Vollbild** (seit iOS 4.2, Android 4.2): Knopf neben dem Umschalter. Tafel, Tab-Leiste und Zahnrad verschwinden, Umschalter,
  Sonne, Standort, Navigationsleiste und Quellenangabe bleiben. Derselbe Knopf führt zurück; Start und Ende eines
  Skitags beenden das Vollbild.
- Ohne GPU (Simulator/VM) vereinfachte schematische Karte.

## Referenz-Code
- iOS: `Features/Map/`, `Infrastructure/Map/MapStyle.swift`, `Core/Matching/ElementPicker.swift`,
  `Core/Geo/PlanProjection.swift`, `Infrastructure/LiveSensors/LiveCompass.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/map/MapStyle.kt`, `app/.../features/map/ResortMap.kt`, `app/.../features/mountain/MountainScreen.kt`

## Plattform-Unterschiede
Android nutzt MapLibre Native Android mit demselben Stil und denselben PMTiles (`pmtiles://file://…`, beim ersten
Start aus den App-Daten kopiert). Der Pistenplan ist ein zoombares Bild mit Standort-Punkt.
