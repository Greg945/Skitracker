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

- Zeile 1, Kopf: `{"name":…,"source":…,"startDate":"<ISO 8601>","type":"header","version":<n>}`, optional
  `"imuFile":"<name>.skimotion"` (Begleitdatei mit Bewegungs-Rohdaten, siehe unten; fehlt der Eintrag, wird
  `<gleicher Name>.skimotion` daneben gesucht).
- Danach Ereignisse mit `t` = Sekunden seit `startDate` (3 Nachkommastellen) und `type`:

| `type` | Felder |
|---|---|
| `location` | `lat`, `lon` (7 Stellen), `alt`, `hAcc`, `vAcc`, `speed` (m/s), `speedAcc`, `course` (Grad), `courseAcc`; fehlende Werte weglassen |
| `altitude` | `rel` (relative Höhe in m seit Start, Barometer), `pressure` (kPa) |
| `absAltitude` | `alt`, `acc`, `prec` (absolute Höhe aus dem Barometer, m) |
| `activity` | `activity` (Art, z. B. `stationary`, `walking`, `automotive` …), `confidence`, `since` (s seit `startDate`) |
| `motion` | 1-Hz-Zusammenfassung der 25-Hz-Bewegungssensoren: `peak`, `rms`, `rot`, `n`, optional `yaw`, `turns`, `maxG`, `minG`, `air`; seit iOS 2.2 auch `yawMean` (mittlere Drehrate, rad/s), `yawAngle` (Drehwinkel der Sekunde, rad), `peakAge` (s vom Höchstwert bis Sekundenende) |
| `imu` | Nur Hinweis `n` (Anzahl Messungen im Paket); die Rohdaten selbst stehen in der `.skimotion`-Datei. Beim Lesen überspringen. |
| `truthPose`, `truthTurn` | Nur in synthetischen Test-Replays (`ischgl_fusion_demo`): Sollwerte für Tests (`lat`, `lon`, `alt`, `vE`, `vN`, `roll`, `pitch`, `yaw` bzw. Schwung-Daten). Die App ignoriert sie. |

## Bewegungs-Rohdaten `.skimotion` (Version 1, seit iOS 2.1)

Referenz: `ios/Skitracker/Core/Sensors/ImuFileCodec.swift`. Beispiel: `ios/Skitracker/Resources/Replays/ischgl_fusion_demo.skimotion`.

Binär, **Little Endian**, Begleitdatei zur `.skireplay` (Profile Technik/Maximal, 50 bzw. 100 Hz).

- Kopf, 20 Byte: `"SKIM"` (4 Byte ASCII), `UInt16 Version` (1), `UInt16 Referenzsystem` (0 = Lage mit beliebiger
  x-Achse, z senkrecht), `Float32 Rate (Hz)`, `Float64 Startdatum` (Sekunden seit 1.1.2001 UTC).
- Danach Blöcke (einer pro Sekunde): `UInt8 Flags` (Bit 0 = Nutzdaten LZFSE-komprimiert, Standard aus),
  `UInt32 Länge der Nutzdaten`, Nutzdaten:
  `Float64 Anker-Datum` (Sekunden seit 2001), `Float64 Anker-Laufzeit` (Sekunden seit Gerätestart), `UInt32 Anzahl`,
  dann je Messung 44 Byte: `Float32 Laufzeit-Versatz zum Anker` (s), gesamte Beschleunigung `f xyz`
  (Schwerkraft + Nutzerbeschleunigung im Gerätesystem, g; flach mit Display nach oben ≈ (0, 0, −1)),
  Drehrate `ω xyz` (rad/s), Lage-Quaternion `q xyzw` (Referenz: z senkrecht, Nord beliebig), je `Float32`.
  Die Drehrichtung der Quaternion prüft der Leser selbst (`FusionInput.convention`).
- Zeit einer Messung = Anker-Datum + Versatz. Ein abgeschnittener letzter Block (Absturz beim Schreiben) wird
  übersprungen.
- Achsen und Vorzeichen wie iOS `CMDeviceMotion` (`gravity + userAcceleration` in g, `rotationRate`, `attitude.quaternion`).
  Android muss seine Sensorwerte vor dem Schreiben in diese Konvention umrechnen.

## Band-Rohdaten `.skiband` (Version 1, nur Android seit 4.94)

Referenz: `android/core/src/main/kotlin/com/greg/skitracker/core/band/BandStream.kt`. Nur für den Band-Test, Begleitdatei mit gleichem Namen
wie `.skireplay` und `.skimotion`. Text, eine Zeile je Paket, erste Zeile `skiband,1`.

- Paket: `Sensor,Bandzeit,Handyzeit,Appzeit,Zähler,x,y,z,x,y,z,…`. Sensor 33 = Beschleunigung, 34 = Gyroskop. Zeiten in ms seit 1970: Uhr des
  Bands, Ankunft in der Band-App, Ankunft in Skitracker. Zähler leer, wenn nicht lesbar.
- Werte sind Rohwerte: Beschleunigung × 0,0023928226 = m/s², Gyroskop × 0,07085 = °/s. −32768 auf mindestens zwei Achsen = ungültig.
- Ereignis: `#,Appzeit,Text` (`verbunden`, `getrennt` …).

## Clip `.skiclip` (Version 1, seit iOS 4.97 und Android 4.94 Build 143.5)

Referenz: `ios/Skitracker/Core/Coach/CoachClip.swift`, `android/core/src/main/kotlin/com/greg/skitracker/core/coach/CoachClip.kt`.
Ein Video für die KI-Technikanalyse mit seiner Startzeit. Nacheinander: 8 Byte `SKCLIP1\n`, UInt32 little endian = Länge des Kopfs,
Kopf als JSON (UTF-8), danach die MP4-Datei (höchstens 500 MB).

| Feld | Bedeutung |
|---|---|
| `id` | 8 bis 64 Zeichen aus `A–Z a–z 0–9 -` |
| `start` | Beginn des Videos, Sekunden seit 1970. Wahre Zeit, wenn `uncertainty` da ist, sonst die Uhr des filmenden Handys |
| `duration` | Länge in s |
| `uncertainty` | optional, Ungenauigkeit des Uhrenvergleichs in s |
| `lat`, `lon` | optional, Standort der Kamera |
| `filmer` | optional, Name aus dem Profil |
| `v` | 1 |

## Trackpunkte (binär, in Speicher und Backup)

Referenz: `ios/Skitracker/Core/Tracking/TrackPoint.swift` (`TrackPointCodec`).

- 1 Byte Version: `1` = ohne Bewegungsdaten (36 Byte je Punkt), `2` = mit Bewegungsdaten (52 Byte je Punkt),
  `3` = mit Bewegungsdaten und Kurvenlage (64 Byte je Punkt, seit iOS 2.2; wird beim Schreiben verwendet, sobald ein
  Punkt Bewegungsdaten hat), `4` = ohne Bewegungsdaten mit Höhenquelle (45 Byte je Punkt, seit iOS 3.1),
  `5` = mit Bewegungsdaten, Kurvenlage und Höhenquelle (73 Byte je Punkt, seit iOS 3.1). Geschrieben werden seit iOS 3.1
  nur 4 und 5. Lesen muss alle fünf Versionen können.
- Je Punkt, **Little Endian**, ohne Füllbytes:
  `Float64 Zeit` (Sekunden seit **1.1.2001 00:00 UTC**, Apple-Referenzdatum), `Float64 lat`, `Float64 lon`,
  `Float32 Höhe (m)`, `Float32 Tempo (m/s)`, `Float32 horizontale Genauigkeit (m)`;
  bei Version 2 zusätzlich `Float32 yawRate`, `Float32 turnSwitches`, `Float32 maxG`, `Float32 airtime`
  (alle `NaN`, wenn der Punkt keine Bewegungsdaten hat);
  bei Version 3 zusätzlich `Float32 lean` (Kurvenlage, Grad, Vorzeichen = Richtung), `Float32 radius` (m),
  `Float32 meanYawRate` (rad/s), jeweils `NaN` = kein Wert.
  Version 4 = Felder von Version 1, Version 5 = Felder von Version 3, jeweils zusätzlich am Ende:
  `Float32 gpsAltitude` (rohe GPS-Höhe des Fixes in m, `NaN` = Punkt ohne Fix), `Float32 gpsVerticalAccuracy` (m, `NaN`),
  `UInt8 altitudeSource` (`0` = unbekannt, `1` = Barometer, `2` = GPS). Die gespeicherte Höhe ist die Live-Höhe; die
  nachträgliche Prüfung (siehe `features/altitude.md`) rechnet sie beim Lesen neu und ändert die Datei nicht.
- Android: Zeit = `epochSeconds - 978307200`.

## Backup (JSON, `BackupFile.currentVersion` = 1)

Referenz: `ios/Skitracker/Infrastructure/Backup/BackupService.swift`.

```json
{
  "version": 1,
  "exportedAt": "<ISO 8601>",
  "appVersion": "2.6 (Build 16)",
  "days": [
    {
      "id": "<UUID>", "startDate": "<ISO 8601>", "endDate": "<ISO 8601>", "resortID": "ischgl", "note": null,
      "distance": 0, "movingTime": 0, "maxSpeed": 0, "ascent": 0, "descent": 0,
      "maxAltitude": 0, "minAltitude": 0, "pointCount": 0, "mode": "ski",
      "points": "<Base64 der Trackpunkte, Format oben>",
      "fusedRuns": [
        { "startDate": "<ISO 8601>", "endDate": "<ISO 8601>", "algorithmVersion": 1,
          "payload": "<Base64, Format „Fusionierte Abfahrt“ unten>" }
      ]
    }
  ]
}
```

Seit iOS 4.0 darf ein Tag `edits` haben (Korrekturen von Hand, `features/day-edit.md`):
`{"trimStart": "<ISO 8601>", "trimEnd": "<ISO 8601>", "kinds": [{"start": "…", "end": "…", "kind": "run"}], "original": {…}}`.
Seit iOS 4.5 dazu optional `"gpsAltitudeOnly": true` (Höhe nur aus dem GPS); fehlt = nein. Android liest und schreibt es seit 4.5.
Seit iOS 4.82 darf neben `days` ein Feld `ratings` stehen: eigene Pisten-Bewertungen, Format wie „Bewertungen“ bei der Live-Crew.
`points` bleibt dabei ungekürzt; die Kennzahlen des Tages sind schon die korrigierten, `original` enthält die davor.

Daten ISO 8601, Schlüssel sortiert. `fusedRuns` (seit iOS 2.3) fehlt, wenn ein Tag keine fusionierte Abfahrt hat.
Erkannte Abfahrten/Liftfahrten sind **nicht** im Backup, sie werden nach dem
Einlesen aus den Punkten neu berechnet. Unbekannte Felder beim Lesen ignorieren, fehlende tolerant behandeln.

## Fusionierte Abfahrt (binär, Version 2 seit iOS 2.7, Version 1 seit iOS 2.3)

Referenz: `ios/Skitracker/Core/Fusion/FusedRunCodec.swift`. Gespeichert je Abfahrt und im Backup (`fusedRuns.payload`).

**Little Endian**: `UInt8 Version` (2, alt 1), `UInt32 Länge` + JSON-Kopf (`startDate` als Sekunden seit 2001 wie
Swifts `JSONEncoder`-Standard, `frame` = Ursprung `latitude`/`longitude`/`altitude`, `quality`, `algorithmVersion`),
`UInt32 Anzahl`, dann je Messung `Float32`: `t` (s seit `startDate`), Position `east`, `north`, `up`
(m relativ zum Ursprung), Tempo `vEast`, `vNorth`, `vUp` (m/s), Lage `q xyzw`, `σ east/north/up` (m),
Körpertempo (m/s, über 2 s gemittelt) – Version 1: diese 15 Werte = 60 Byte; Version 2 dazu
`imuForceLateral` (spezifische Kraft quer zur Fahrtrichtung, links positiv) und `imuForceUp` (nach oben), m/s²,
aus der IMU mit der geglätteten Lage gedreht, `NaN` = keine; 17 Werte = 68 Byte. 25 Messungen pro Sekunde.
`quality` hat seit 2.7 optional `bodyTurnRatio` (Drehrate der Bahn / des iPhones). Leser müssen beide
Versionen lesen. Ergebnisse mit anderer `algorithmVersion` als
der der App werden nicht angezeigt; liegen Rohdaten vor, wird die Abfahrt neu gerechnet.

## Skigebiets-Pakete

Referenz: `ios/Skitracker/Resources/Resorts/<id>/` (erzeugt mit `ios/Tools/fetch_resort.py`).
`<id>.resort.json` (Name, Grenzen, Teilgebiete), `<id>.runs.geojson`, `<id>.lifts.geojson` (OpenSkiMap, ODbL),
`<id>.basemap.pmtiles`, `<id>.terrain.pmtiles`, `<id>.pistenplan.jpg` + `.json` (Passpunkte `points`,
aufgemalte Pistennummern `labels` mit `ref`, `x`, `y` in Pixeln des Originalbilds; `labels` darf fehlen).
`<id>.hillshade.webp` + `.json` (seit 5.10, darf fehlen; `ios/Tools/make_hillshade.py`): graue Bergschattierung als ein Bild mit durchsichtigem Rand,
`{"coordinates": [[lon, lat] × 4]}` = Ecken oben links, oben rechts, unten rechts, unten links.
`<id>.hours.json` (seit iOS 4.0, darf fehlen): übliche Betriebszeiten, `{"asOf": …, "source": …, "lifts": {"lift:A1": [510, 960]}}`,
Minuten ab Mitternacht Ortszeit.
`<id>.pois.json` (seit iOS 4.1, darf fehlen; `ios/Tools/fetch_pois.py`): Orte am Berg aus OpenStreetMap (ODbL),
`{"asOf": …, "source": …, "places": [{"id": "way/1", "kind": "hut", "name": "Alp Trida", "lat": 46.9, "lon": 10.3}]}`, `kind` = `hut`, `toilet` oder
`rescue`, `name` darf fehlen.
`<id>.restaurants.json` (seit Android 4.90 Build 139.3, darf fehlen, seit iOS 4.93 bei den anderen Dateien): Infos und
Speisekarten zu den Orten mit `kind` = `hut`, `{"asOf": …, "restaurants": [{"id": "way/1", "summary": …, "service": ["table", "self"],
"mood": "party", "moodNote": …, "season": …, "hours": …, "kitchen": …, "phone": …, "web": …, "source": …, "specialties": […],
"menu": {"url": …, "currency": "EUR", "note": …, "sections": [{"title": …, "items": [{"name": …, "price": 21, "note": …}]}]}}]}`. `menu.euro` (seit Android 4.91 Build 140.2, sonst 1) = so viele Euro
zählt eine Einheit von `currency`. `menu.photos` (seit Android 4.92 Build 141.1, fehlt bei PDFs) = Jahr des ältesten Fotos, wenn die Karte aus
Google-Maps-Fotos abgelesen ist; `url` zeigt dann auf den Ort in Google Maps. `price` fehlt, wenn er nicht lesbar war. Kindergerichte stehen in einem Abschnitt, dessen Titel mit „Kinder“ beginnt. `id` wie in
`pois.json`, `mood` = `calm`, `lively` oder `party`. Pflicht sind nur `id`, `summary` und `source`.
`<id>.webcams.json` (seit 5.08, darf fehlen): Links zu Kameras, höchste zuerst, `{"asOf": …, "source": …, "webcams": [{"name": "Idalp", "elevation": 2320,
"kind": "webcam", "url": "https://…"}]}`, `kind` = `panorama`, `live` oder `webcam`, `elevation` darf fehlen, `url` nur `https`. Verhalten: `features/webcams.md`.
`<id>.bus.json` (seit 5.11, darf fehlen; `ios/Tools/make_bus.py`): Busplan im Tal für einen Winter, `{"asOf", "source", "url", "start", "end", "valley", "stops": [{"name", "lat", "lon"}],
"services": {"<Kennung>": "0110…"}, "trips": [{"line", "service", "calls": [[Haltestelle, Minute], …], "exitOnly"}]}`. `services` hat ein Zeichen je Tag ab `start` („1“ = fährt), `calls` die Nummer
in `stops` und die Minute ab Mitternacht (Ortszeit), `lat`/`lon` und `exitOnly` dürfen fehlen. Verhalten: `features/bus.md`.
Die Dateien sind plattformneutral. Android nutzt dieselben Dateien (beim ersten Sync entscheiden: aus
`ios/` mit einbinden oder nach `shared/` verschieben).
Seit iOS 3.0 liest die App aus `runs.geojson` auch die **Höhe je Punkt** (dritte Koordinate) für die Navigation
(Richtung bergab). Lift-Linien laufen von der Tal- zur Bergstation.

### Pisten-Videos `<id>.videos.json` (Format 1, seit iOS 3.2)

Optional im Skigebiets-Paket, höchstens ein Eintrag je Pistennummer. Verhalten: `features/piste-videos.md`.

```json
{
  "format": 1,
  "checked": "2026-12-22",
  "videos": [
    { "ref": "7a", "video": "YQtBBJ469_A", "start": 375, "end": 520, "coverage": "full",
      "title": "…", "channel": "Chasing Snow" }
  ]
}
```

`ref` = Pistennummer wie in `runs.geojson`, `video` = YouTube-ID, `start`/`end` in ganzen Sekunden (`end` fehlt = bis zum
Schluss), `coverage` = `full` oder `partial` (nur ein Teil der Piste), `checked` = Tag der letzten Prüfung.

## Crew-Karte `.skicrew` (JSON, Format 1, iOS 3.0 bis 4.2)

**Seit 4.3 entfallen** (iOS und Android), die Werte kommen über die Live-Crew (`stats`, unten).

Visitenkarte eines Fahrers zum Tauschen ohne Server (AirDrop, Nachricht, Dateien). Referenz: `ios/Skitracker/Core/Crew/Crew.swift`.
Datumswerte ISO-8601 (ganze Sekunden), Einheiten SI wie im Backup.

```json
{
  "format": 1,
  "id": "UUID (bleibt je Gerät gleich)",
  "name": "Greg",
  "color": "#3A5BF0",
  "updated": "2026-12-20T14:00:00Z",
  "resortID": "ischgl",
  "days": 4, "runs": 42,
  "descent": 18400.0, "distance": 96000.0, "topSpeed": 21.4,
  "longestAirtime": 1.2, "maxLean": 48.0, "maxG": 1.31,
  "pistes": ["piste:1", "piste:14"], "pisteTotal": 77,
  "isDemo": false
}
```

`topSpeed` in m/s, `descent`/`distance` in m, `longestAirtime` in s, `maxLean` in Grad, `maxG` in g (optional).
`pistes` sind `Piste.groupKey`. Leser sind tolerant: nur `id` und `name` sind Pflicht, fehlende Felder bekommen
Standardwerte. Eine Karte mit höherem `format` wird abgelehnt. Gleiche `id` ersetzt den alten Stand.

## Freunde, auf der Leitung „Crew“ (Format 1, seit iOS 3.5 und Android 0.5)

Seit iOS 5.02 und Android 4.94 Build 143.16 ist **jede Freundschaft eine eigene „Crew“ mit genau zwei Mitgliedern** und eigenem Schlüssel (`pair`). Ältere
Crews mit bis zu 12 Mitgliedern gelten weiter; darin sind alle miteinander befreundet, außer zwei haben die Freundschaft beendet (`DELETE …/friends/…`).

Verhalten: `features/live-crew.md`. Referenz: `server/src/`, `ios/Skitracker/Core/Crew/LiveCrew.swift`,
`android/core/.../core/crew/LiveCrew.kt`. Alle drei müssen gleich bleiben.

**Kennungen:** Base64url ohne Auffüllzeichen. Crew, Mitglied und Einmal-Code je 16 zufällige Bytes (22 Zeichen),
Schlüssel der Crew und Geheimnis des Mitglieds je 32 Bytes (43 Zeichen).

**Einladung:** `https://<server>/j#1.<crew>.<schlüssel>.<code>`, in der App `skitracker://join#1.<crew>.<schlüssel>.<code>`.
Die App findet sie auch mitten in einer Nachricht.

**Verschlüsselt** (AES-256-GCM): `base64url(Nonce 12 Byte | Text | Prüfsumme 16 Byte)`, mitgeprüft wird
`skitracker-crew-1|<crew>|<mitglied>|<profile, position, ratings oder photo>`. Inhalt JSON:
- Profil `{"name":"Zoë","color":"#7A5CFF"}` (Name höchstens 40 Zeichen und 160 Byte)
  - seit iOS 5.02 wahlweise `"pid":"<22 Zeichen>"`: 16 zufällige Bytes, fest je Handy und in jeder Freundschaft gleich. Daran erkennt die App, dass zwei
    Einträge dieselbe Person sind. Fehlt sie (ältere App), gilt die Mitglieds-Kennung.
  - seit iOS 4.0 wahlweise `"meet":{"t":1797940800,"lat":46.98,"lon":10.31,"title":"Idalp","at":1797944400}`: Treffpunkt, `t` = gesetzt
    am, `at` = ausgemachte Zeit (darf fehlen), Titel höchstens 40 Zeichen und 160 Byte. Es gilt der neueste von mir und meinen Freunden; ohne
    `lat`/`lon` hat ihn sein Absender aufgehoben. Verfällt 10 h nach `at` bzw. `t`.
  - seit iOS 4.3 wahlweise `"stats":{"winter":2026,"days":7,"runs":88,"descent":41300,"distance":212000,"top":22.4,"pistes":31,"of":77,
    "air":0.9,"lean":52,"today":{"day":"2026-12-23","runs":9,"descent":4120,"top":20.1}}`: Werte des neuesten Winters
    (`winter` = Startjahr), Pisten über alle Winter (`pistes` von `of`), Strecken in m, Tempo in m/s, Sprung in s, Kurvenlage
    in Grad. `air`, `lean` und `today` dürfen fehlen; `today` gilt nur am genannten Kalendertag. Leser begrenzen die
    Werte. Das verschlüsselte Profil darf höchstens 1400 Zeichen haben.
- Position `{"t":1797940800,"lat":46.98123,"lon":10.31456,"speed":13.4,"activity":"run"}`: `t` in s seit 1970, 5 Nachkommastellen,
  Tempo in m/s, `activity` = `run`, `lift` oder `idle` (Unbekanntes wie `idle` behandeln)
  - seit iOS 4.0 wahlweise `"fall":1797940800`: unbeantworteter Sturz-Hinweis, Zeitpunkt in s seit 1970
- Profilbild (seit iOS 5.02): hier kein JSON, sondern die Bytes des JPEG, höchstens 256 × 256 Pixel und 60.000 Byte, verschlüsselt höchstens 81.000 Zeichen
- Bewertungen (seit iOS 4.82) `{"ratings":{"piste:1":{"g":["view","wide"],"n":"Früh am besten","s":5,"t":1797940800}},"reports":{"piste:1":{"c":"icy","t":1797940800}}}`,
  je `Piste.groupKey`. `s` = Sterne 1 bis 5, `t` = geändert in s seit 1970, `g` und `n` dürfen fehlen. Kommentar `n`: eine Zeile, höchstens 100 Zeichen
  und 240 Byte. Eigenschaften `g`: `view`, `carving`, `wide`, `varied`, `easygoing`, `crowded`, `narrow`, `flat`, `bumpy`. Zustand `c`: `groomed`,
  `powder`, `icy`, `slushy`, `moguls`, `stones`, `crowded`; gilt nur am Kalendertag von `t`. Unbekanntes wird übersprungen, ohne den Rest zu verwerfen.
  Verschlüsselt höchstens 32.000 Zeichen; der Absender lässt sonst zuerst die ältesten Zeiten weg, dann die ältesten Kommentare, dann die ältesten Bewertungen.
  - seit 5.08 wahlweise daneben `"times":{"piste:1":{"i":0,"l":1840,"s":[0,163,321,488,640,801,955,1120,1287,1450],"t":1797940800,"v":62}}`: beste Fahrt je Piste
    (`features/friend-times.md`), nur mit „Meine Werte zeigen“, nie im Backup. Zehn Messstellen bei 5, 15 … 95 % der Pistenlinie (`PisteProfile`, 20-m-Raster);
    `i` = Nummer der ersten erreichten (0 bis 9), `s` = Zeit ab dort in Zehntelsekunden (beginnt mit 0, streng steigend, mindestens 2 und höchstens 10 − `i` Werte),
    `l` = Länge der Linie in m (mehr als 15 m Unterschied = andere Kartendaten, kein Vergleich), `t` = Beginn in s seit 1970, `v` = Spitze in km/h.

**Clips** (KI-Technikanalyse, `features/ai-technique.md`): Kennung = die 16 Byte der UUID aus dem Clip-Kopf in Base64url. Das MP4 geht in Stücken von
1 MiB (1.048.576 Byte), höchstens 64, jedes für sich verschlüsselt: `Nonce 12 | Bytes | Prüfsumme 16`, hier ohne Base64. Mitgeprüft wird
`skitracker-crew-1|<crew>|<absender>|clip.<clip>.<n>`. `info` ist wie ein Profil verschlüsselt, Art `clip.<clip>`, Inhalt
`{"header":{…},"size":12345678}`: `header` wie bei `.skiclip`, `size` = Länge des MP4 in Byte. Der Server löscht nach 7 Tagen, höchstens 300 Stücke je Crew.

**Prüf-Datensatz** (in den Tests beider Apps, ergibt genau die zwei Beispiele oben): Crew `AQEBAQEBAQEBAQEBAQEBAQ`, Mitglied
`AgICAgICAgICAgICAgICAg`, Schlüssel `AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8`

```
profile  ZGVmZ2hpamtsbW5vMzmwBxSMdKQcODArcUdG3yGtamX5TslQhObtfbjl42rp1V6X5HzS_fMLQr76hO7haQ
position ZGVmZ2hpamtsbW5vMzmqREPYYacJW2vY4lVa0WCuZ36pVsdEieiUecmQiWr4hi7idiOrKs7CTArLbui8az79gwJwcBvUxYD0juLR437lr3f0cRl3_gHPPvVXbOBpKjX6VKtiGfDTxQ8
```

**Server** (JSON, immer mit `Authorization: Bearer <mitglied>.<geheimnis>`; der Server speichert nur den SHA-256 davon):

| Anfrage | Inhalt | Antwort |
|---|---|---|
| `PUT /v1/crews/<crew>` | `{profile, pair?}` | 201, gründet die Gruppe. `pair: true` = Freundschaft, höchstens 2 Mitglieder |
| `POST /v1/crews/<crew>/invites` | – | 201 `{code, expiresIn}` |
| `POST /v1/crews/<crew>/join` | `{code, profile}` | 200 |
| `POST /v1/crews/<crew>/sync` | `{watching, position?, profile?}` (`position: null` löscht sie) | `{watched, members: [{id, owner, profile, position, age, ratings, photo}], clips, invites}`, `clips` = Anzahl wartender Clips (fehlt beim alten Server), `age` in s, `ratings` und `photo` = Stand der Bewertungen bzw. des Profilbilds oder null, `invites` = Zahl der offenen Einladungen |
| `POST /v1/crews/<crew>/ratings` | `{ratings?}` (`null` löscht die eigenen, fehlt = nur abrufen) | `{members: [{id, ratings, version}]}`, nur wer welche hat |
| `POST /v1/crews/<crew>/photos` | `{photo}` (`null` löscht es) | 200, eigenes Profilbild |
| `GET /v1/crews/<crew>/photos/<mitglied>` | – | `{photo, version}` |
| `POST /v1/crews/<crew>/clips` | `{id, to, parts, info}` | 201 `{have: [n, …]}`, die Stücke, die schon da sind. Wiederholen ist erlaubt |
| `PUT /v1/crews/<crew>/clips/<clip>/<n>` | Stück `n` ab 0, Binärdaten, höchstens 1 MiB + 28 Byte | 200 |
| `GET /v1/crews/<crew>/clips` | – | `{clips: [{id, from, parts, info}]}`, nur vollständige an mich |
| `GET /v1/crews/<crew>/clips/<clip>/<n>` | – | Binärdaten, nur für den Empfänger |
| `DELETE /v1/crews/<crew>/clips/<clip>` | – | 200, Empfänger oder Absender |
| `DELETE /v1/crews/<crew>/members/<mitglied>` | – | 200, sich selbst oder als Gründer andere |
| `DELETE /v1/crews/<crew>/friends/<mitglied>` | – | 200, beendet die Freundschaft der beiden in einer Gruppe mit mehreren: Sie sehen nichts mehr voneinander |
| `GET /j` | – | Webseite zur Einladung |

Fehler `{"error": …}`: `bad_request` 400, `bad_credentials`/`bad_secret` 401, `not_a_member`/`not_owner` 403,
`crew_not_found`/`no_recipient`/`no_clip`/`no_photo`/`not_found` 404, `crew_full`/`crew_exists`/`member_exists`/`clip_exists`/`clips_full` 409, `invite_expired` 410, `slow_down` 429,
`server_error` 500.
