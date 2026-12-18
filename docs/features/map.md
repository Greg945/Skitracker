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
- Ohne GPU (Simulator/VM) vereinfachte schematische Karte.

## Referenz-Code
- iOS: `Features/Map/`, `Infrastructure/Map/MapStyle.swift`, `Core/Matching/ElementPicker.swift`,
  `Core/Geo/PlanProjection.swift`, `Infrastructure/LiveSensors/LiveCompass.swift`
- Android: –

## Plattform-Unterschiede
Android nutzt MapLibre Native Android mit demselben Stil und denselben PMTiles.
