# Gemeinsame Dateiformate

Beide Apps müssen diese Formate **gleich** lesen und schreiben. Dann lassen sich Backups zwischen iPhone und
Android-Handy austauschen, und dieselben Replays dienen auf beiden Plattformen als Test-Daten.
Referenz ist der iOS-Code (Pfade unten). Wer ein Format ändert, erhöht dessen Versionsnummer, liest alte
Versionen weiter und trägt die Änderung hier ein. Eine Formatänderung ist immer ein Sync-Punkt für die andere
Plattform (in `SYNC.md` unter „Offen“ vermerken, falls sie nicht sofort mitgezogen wird).

## Replay `.skireplay` (Version siehe `ReplayParser.supportedVersion`)

Referenz: `ios/Skitracker/Infrastructure/Replay/ReplayWriter.swift`, `ReplaySensorSource.swift`.
Beispiele: `ios/Skitracker/Resources/Replays/*.skireplay`.

JSON Lines (eine JSON-Zeile pro Ereignis, UTF-8, Schlüssel sortiert).

- Zeile 1, Kopf: `{"name":…,"source":…,"startDate":"<ISO 8601>","type":"header","version":<n>}`
- Danach Ereignisse mit `t` = Sekunden seit `startDate` (3 Nachkommastellen) und `type`:

| `type` | Felder |
|---|---|
| `location` | `lat`, `lon` (7 Stellen), `alt`, `hAcc`, `vAcc`, `speed` (m/s), `speedAcc`, `course` (Grad), `courseAcc`; fehlende Werte weglassen |
| `altitude` | `rel` (relative Höhe in m seit Start, Barometer), `pressure` (kPa) |
| `absAltitude` | `alt`, `acc`, `prec` (absolute Höhe aus dem Barometer, m) |
| `activity` | `activity` (Art, z. B. `stationary`, `walking`, `automotive` …), `confidence`, `since` (s seit `startDate`) |
| `motion` | 1-Hz-Zusammenfassung der 25-Hz-Bewegungssensoren: `peak`, `rms`, `rot`, `n`, optional `yaw`, `turns`, `maxG`, `minG`, `air` |

## Trackpunkte (binär, in Speicher und Backup)

Referenz: `ios/Skitracker/Core/Tracking/TrackPoint.swift` (`TrackPointCodec`).

- 1 Byte Version: `1` = ohne Bewegungsdaten (36 Byte je Punkt), `2` = mit Bewegungsdaten (52 Byte je Punkt).
- Je Punkt, **Little Endian**, ohne Füllbytes:
  `Float64 Zeit` (Sekunden seit **1.1.2001 00:00 UTC**, Apple-Referenzdatum), `Float64 lat`, `Float64 lon`,
  `Float32 Höhe (m)`, `Float32 Tempo (m/s)`, `Float32 horizontale Genauigkeit (m)`;
  bei Version 2 zusätzlich `Float32 yawRate`, `Float32 turnSwitches`, `Float32 maxG`, `Float32 airtime`
  (alle `NaN`, wenn der Punkt keine Bewegungsdaten hat).
- Android: Zeit = `epochSeconds - 978307200`.

## Backup (JSON, `BackupFile.currentVersion` = 1)

Referenz: `ios/Skitracker/Infrastructure/Backup/BackupService.swift`.

```json
{
  "version": 1,
  "exportedAt": "<ISO 8601>",
  "appVersion": "2.0 (Build 9)",
  "days": [
    {
      "id": "<UUID>", "startDate": "<ISO 8601>", "endDate": "<ISO 8601>", "resortID": "ischgl", "note": null,
      "distance": 0, "movingTime": 0, "maxSpeed": 0, "ascent": 0, "descent": 0,
      "maxAltitude": 0, "minAltitude": 0, "pointCount": 0, "mode": "ski",
      "points": "<Base64 der Trackpunkte, Format oben>"
    }
  ]
}
```

Daten ISO 8601, Schlüssel sortiert. Erkannte Abfahrten/Liftfahrten sind **nicht** im Backup, sie werden nach dem
Einlesen aus den Punkten neu berechnet. Unbekannte Felder beim Lesen ignorieren, fehlende tolerant behandeln.

## Skigebiets-Pakete

Referenz: `ios/Skitracker/Resources/Resorts/<id>/` (erzeugt mit `ios/Tools/fetch_resort.py`).
`<id>.resort.json` (Name, Grenzen, Teilgebiete), `<id>.runs.geojson`, `<id>.lifts.geojson` (OpenSkiMap, ODbL),
`<id>.basemap.pmtiles`, `<id>.terrain.pmtiles`, `<id>.pistenplan.jpg` + `.json` (Passpunkte).
Die Dateien sind plattformneutral. Android nutzt dieselben Dateien (beim ersten Sync entscheiden: aus
`ios/` mit einbinden oder nach `shared/` verschieben).
