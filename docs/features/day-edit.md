# Skitag korrigieren

**Stand:** iOS ✅ seit 4.0, „Neu berechnen“ seit 4.5 (Build 41) · Android ✅ seit 0.7 (Build 26), „Neu berechnen“ seit 4.5 (Build 41)

## Was es tut
Bringt einen falsch aufgezeichneten Tag in Ordnung, z. B. wenn die Heimfahrt im Auto mitgezählt hat.

## Verhalten
- Tagesdetail → Menü „…“ → **Tag korrigieren**, oder direkt aus dem Rückblick nach dem Skitag.
- **Anfang und Ende** mit zwei Reglern abschneiden, Höhenverlauf darüber; was grau ist, zählt nicht.
- **Vorschlag:** Verlässt man nach der letzten Fahrt das Skigebiet und wird dabei länger als 2 min lang schneller als
  8 m/s, schlägt die App vor, die Heimfahrt abzuschneiden.
- **Falsch erkannt:** Abschnitte ab 1 min lassen sich auf Abfahrt, Lift, Pause oder Gehen umstellen. Die Zuordnung zu
  Pisten und Liften rechnet danach neu.
- **Neu berechnen** (seit iOS 4.5):
  - **Höhe nur aus dem GPS:** Alle Punkte bekommen die geglättete GPS-Höhe, als hätte es kein Barometer gegeben. Höhenmeter,
    höchster und tiefster Punkt, Abschnitte und Höhenverlauf ändern sich; Strecke, Zeit und Tempo bleiben. Fertig fusionierte
    Abfahrten bleiben, wie sie sind. Der Schalter fehlt bei Tagen mit weniger als 15 brauchbaren GPS-Höhen (alte Aufzeichnungen).
  - **Test beim Gehen:** macht aus einem Skitag einen Gehtest (Schwellwerte für Gehtempo, zählt nicht in Statistik und Rekorden)
    oder umgekehrt. „Alle Korrekturen zurücknehmen“ ändert die Art des Tages nicht.
- Die Aufzeichnung bleibt vollständig gespeichert. „Alle Korrekturen zurücknehmen“ stellt den Tag genau wieder her.
- Korrekturen überstehen eine Neuberechnung und sind im Backup (`edits`, siehe `../formats.md`).

## Referenz-Code
- iOS: `Core/Tracking/DayEdits.swift`, `DayRepository.setEdits`, `Features/History/DayEditView.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/tracking/DayEdits.kt`, `DayStore.setEdits`, `app/.../features/history/DayEditScreen.kt`

## Plattform-Unterschiede
Android: Anfang und Ende mit einem Doppelregler statt zwei Reglern. Der Rückblick nach dem Skitag zeigt den Vorschlag als Hinweis, Antippen öffnet „Tag korrigieren“.

## Tests
iOS `NightFeatureTests`, Android `DayEditsTest`: abschneiden und zurücknehmen, Lift/Abfahrt tauschen, Neuberechnung, Backup hin und zurück.
