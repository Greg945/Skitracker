# Messqualität, Protokoll und Export

**Stand:** iOS ✅ seit 4.8 · Android ✅ seit 4.8 (Build 45)

## Was es tut
Zeigt, wie gut ein Skitag gemessen wurde, was die Aufzeichnung wann entschieden hat und warum sie abriss. Alles lässt sich exportieren.

## Verhalten
- **Tagesdetail → „Daten“** (aus den gespeicherten Punkten, geht auch für alte Tage):
  - Messqualität: Median, 95 % und Höchstwert der GPS-Genauigkeit (horizontal, vertikal), Abstand der Punkte in Abfahrten, Abdeckung
    (Anteil der Abfahrtszeit mit einem Punkt alle ≤ 3 s), Punkte und Stand-Punkte, Anteil der Höhe aus dem GPS.
  - Urteil: **gut** bei Median ≤ 8 m und Abdeckung ≥ 95 %, **mittel** bei ≤ 15 m und ≥ 80 %, sonst **schwach**.
  - Spitze geprüft (seit iOS 4.33 und Android 4.33, `TopSpeedCheck`): je Abfahrt das mittlere Tempo ± 3 s um die Spitze nach Doppler und nach den
    Orten. „Fraglich“, wenn der Doppler mehr als 2,2 m/s (bei ungenauem GPS Genauigkeit in m ÷ 4) darüber liegt; ohne Urteil bei weniger als 5 Punkten
    oder einem Loch über 2,5 s. Replays: kein Fehlalarm bei 15 Abfahrten, Ausreißer von 30 km/h alle erkannt, von 15 km/h kaum. Die Spitze
    selbst wird nicht verändert.
  - Zeit je Tempo in Stufen von 10 km/h, nur Abfahrten.
  - Lücken ohne GPS-Punkt: in Abfahrten ab 10 s, sonst ab 3 min (dort ist das GPS absichtlich gedrosselt).
  - Abschnitte roh als Tabelle, mit den Versionen von Erkennung und Auswertung.
  - Export: Trackpunkte (CSV), Abschnitte (CSV), Track (GPX, eine Spur je Abschnitt). Enthält den genauen Weg mit Uhrzeit.
- **Heute, Tafel hochgezogen → „Messung“**: Genauigkeit, Rate, Alter des letzten Punkts, Doppler-Tempo, Höhenquelle, verworfene Orte und
  Tempo-Sprünge. Von dort zu „Sensoren live“.
- **Protokoll** (Einstellungen → Entwickler, und im Tagesdetail): eine Textdatei pro Tag in „Dateien → Skitracker → Protokolle“,
  Zeilen wie `14:05:12.345 [GPS] …`. Bereiche APP, TAG, GPS, AKKU, HOEHE, STURZ, IOS. Start, Ende, Neustart, Wechsel der GPS-Rate, Lücken ab 15 s in Fahrt,
  Wechsel der Höhenquelle, Sturz-Hinweise, Speicherwarnungen; alle 10 min Akku, Wärme, Punkte. **Ohne Positionen**, nur auf dem Gerät,
  60 Tage lang.
- **Berichte von iOS** (MetricKit, etwa einmal am Tag, seit 4.32 ebenfalls nur 60 Tage lang): Abstürze und warum die App im Hintergrund beendet wurde, als Zeile im
  Protokoll und vollständig als JSON daneben.

## Referenz-Code
- iOS: `Core/Analysis/RecordingQuality.swift`, `Core/Analysis/TopSpeedCheck.swift`, `Core/Analysis/DayExport.swift`, `Infrastructure/System/RecordingLog.swift`,
  `Features/History/DayDataPage.swift`, `Features/Debug/RecordingLogView.swift`, `Features/Today/LiveMeasurementCard.swift`

## Plattform-Unterschiede
Die Berichte von iOS gibt es auf Android nicht. Dort schreibt die App beim Start, warum Android sie zuletzt beendet hat
(`ApplicationExitInfo`, Bereich SYSTEM), z. B. „vom System beendet (z. B. Akku-Optimierung)“. Die Protokolle liegen in den
App-Dateien (`Android/data/com.greg.skitracker/files/Protokolle`); auf Android ist der Entwickler-Bereich versteckt (7× auf die Version).
Android: `core/.../core/analysis/RecordingQuality.kt`, `core/.../core/log/RecordingLog.kt`, `app/.../features/history/DayDataPage.kt`,
`app/.../features/debug/RecordingLogScreen.kt`

## Tests
`RecordingQualityTests`: Urteil, Lücken, Export-Zeilen, Protokoll. Offen am Gerät: ob iOS die Berichte bei selbst signierten Apps liefert.
