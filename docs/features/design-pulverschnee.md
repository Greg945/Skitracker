# Design „Pulverschnee“

**Stand:** iOS ✅ seit 2.0 · Android 🟡 Farben und Abstände übernommen, Bausteine offen

## Was es tut
Helles, ruhiges Erscheinungsbild mit gezeichneter Berglandschaft; drei Tabs Heute, Berg, Saison.

## Verhalten
- Immer hell. Tinte `#1F2347` für Text, Akzent Violett `#6A55D9`, Pisten blau `#3B6FE0`, Lifte rosa `#DB4F94`,
  Verlauf Rosa → Violett nur auf dem Hauptknopf. Alle Werte in den Theme-Dateien.
- Bausteine: gezeichnete Landschaft (statisch), Tagesrelief (Sägezahn: Lift hoch rosa, Piste runter blau),
  milchige Tafeln, weiße Innenflächen, runde Symbolknöpfe, Schieber zum Starten.
- Keine Versalien, keine Leuchteffekte, Schrift höchstens Semibold. Keine festen Farben/Größen in Bildschirmen.
- Einstellungen als Blatt über das Zahnrad.

## Referenz-Code
- iOS: `DesignSystem/Theme.swift`, `Components.swift`, `StatGrid.swift`
- Android: `android/app/src/main/kotlin/com/greg/skitracker/designsystem/Theme.kt`

## Plattform-Unterschiede
Android: Material-3-Navigationsleiste statt iOS-Tab-Bar, sonst gleiche Farben und Formen.
