# Skitracker – Gesamtplan

Stand: 5. Dezember 2026 (überarbeitet nach Gregs Antworten) · Status: Planung, noch kein App-Code
Kurzfassung und Arbeitsregeln stehen in `../CLAUDE.md`. Dieses Dokument ist der ausführliche Plan.

---

## 1. Ziel

Eine Ski-Tracking-App für das iPhone, die einen Skitag vollautomatisch im Hintergrund aufzeichnet,
jede Abfahrt und jede Liftfahrt einzeln erkennt, sie den echten Pisten und Liften des Skigebiets
zuordnet und alles auf einer interaktiven Karte zeigt. Erstes (und vorerst einziges) Skigebiet:
**Silvretta Arena Ischgl–Samnaun** (ca. 239 Pistenkilometer, ca. 45 Anlagen, 1.377–2.872 m).

Leitprinzipien, in dieser Reihenfolge:

1. **Akku zuerst, Genauigkeit dicht dahinter.** Ein Skitag dauert 6–8 Stunden in der Kälte.
   Die App darf über den Tag deutlich weniger als die Hälfte des Akkus brauchen (Ziel im Profil
   „Ausgewogen“: unter 25 %).
2. **Komplett offline.** Am Berg ist der Empfang schlecht, und in Samnaun (Schweiz) fällt
   Roaming an. Tracking, Erkennung, die ganze Karte (Basiskarte, Gelände, Pisten, Lifte)
   und der Pistenplan funktionieren ohne Netz. Das ist eine feste Anforderung von Greg.
3. **Erweiterbar.** Neue Skigebiete, neue Kennzahlen und neue Bildschirme kommen dazu,
   ohne bestehende Module umzubauen.
4. **Testbar ohne iPhone.** Weil Xcode 26.6 nicht auf das iPhone mit iOS 27 installieren kann,
   muss jede Logik im Simulator und in Unit-Tests mit Aufzeichnungen prüfbar sein.

## 2. Rahmenbedingungen

| Punkt | Wert | Folge |
|---|---|---|
| Zielgerät | iPhone 14 (kein Pro), iOS 27.2.1 | Barometer, Beschleunigung, Gyroskop, Magnetometer, GPS (nur L1, kein Zweifrequenz-GPS). Keine Dynamic Island, Live-Aktivität nur auf dem Sperrbildschirm |
| Entwicklung | Xcode 26.6 (Build 17F113), iOS-26-SDK | Keine iOS-27-APIs nutzen. Deployment Target 26.5 (läuft auf iOS 27) |
| Debugging | Nur Simulator | Kein Live-Debugging auf dem Gerät, siehe Abschnitt 9 |
| Installation | Kein bezahltes Entwicklerkonto. Unsigniertes IPA aus Xcode, Signieren und Installieren unter Windows (z. B. Sideloadly) mit kostenloser Apple-ID | Siehe Abschnitt 2.1: 7 Tage gültig, Einschränkungen bei Erweiterungen |
| Datenhaltung | Nur lokal auf dem iPhone, kein Apple Health, keine Cloud | Export/Backup-Funktion wichtig (Abschnitt 2.1) |
| Simulator | iPhone 17 / 17e (iOS 26.x) | 17e hat fast dieselbe Bildschirmgröße wie das iPhone 14 |
| Projekt | `Skitracker.xcodeproj`, Ordner-synchronisierte Gruppen (objectVersion 77) | Neue Dateien in `Skitracker/` landen automatisch im Target |
| Swift | Swift 5 Sprachmodus, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, Approachable Concurrency | Hintergrundarbeit explizit mit `nonisolated`/eigenen Actors auslagern |
| Persistenz | SwiftData | Siehe Abschnitt 6 zur Speicherung der Trackpunkte |

**Wichtig zum Simulator:** Der Simulator hat kein Barometer, keine Bewegungssensoren und keinen
Akku-Verbrauch, der etwas aussagt. Die eingebaute GPX-Simulation von Xcode liefert nur
Koordinaten mit konstanter Geschwindigkeit, ohne Höhe und ohne echte Zeitstempel. Deshalb baut
die App einen eigenen **Replay-Modus** (Abschnitt 9), der komplette Sensoraufzeichnungen
(GPS mit Höhe und Zeit, Barometer, Bewegung) in die echte Tracking-Pipeline einspeist.

### 2.1 Weg aufs iPhone: unsigniertes IPA + Signieren unter Windows

Xcode 26.6 kann ohne Geräte-Unterstützung für iOS 27 nicht direkt installieren oder debuggen,
aber es kann sehr wohl **für ein Gerät bauen** (arm64, iOS-26-SDK). Das gebaute App läuft auf
iOS 27. Ablauf:

1. Archiv ohne Signatur bauen (Skript `Tools/build_ipa.sh`):
   ```bash
   xcodebuild -project Skitracker.xcodeproj -scheme Skitracker -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/Skitracker.xcarchive \
     CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" archive
   ```
   Danach `Payload/Skitracker.app` aus dem Archiv in eine ZIP packen und in
   `Skitracker.ipa` umbenennen.
2. Unter Windows mit **Sideloadly** (oder AltStore) und einer kostenlosen Apple-ID signieren
   und per USB installieren.
3. Auf dem iPhone den **Entwicklermodus** aktivieren (Einstellungen → Datenschutz & Sicherheit)
   und dem Entwicklerzertifikat vertrauen (Einstellungen → Allgemein → VPN & Geräteverwaltung).

Grenzen mit kostenloser Apple-ID und was daraus für die Architektur folgt:

| Grenze | Folge für die App |
|---|---|
| Signatur läuft nach **7 Tagen** ab, danach startet die App nicht mehr | Vor jedem Skiurlaub neu signieren. Die App zeigt in den Einstellungen das Ablaufdatum der Signatur, falls auslesbar (`embedded.mobileprovision`), und warnt einige Tage vorher. |
| Neu-Installation muss die **gleiche Bundle-ID** behalten, sonst sind die Daten weg | Bundle-ID fest `com.greg.Skitracker` (in Sideloadly nicht ändern lassen). Zusätzlich **Export/Import aller Daten** (eine Archivdatei über die Dateien-App) als Backup. |
| Höchstens 3 Apps gleichzeitig, ca. 10 App-IDs pro Woche; **jede App-Erweiterung zählt als eigene App-ID** | Möglichst **keine App-Erweiterungen**. Widgets (bräuchten eine Erweiterung und App-Groups) rücken nach hinten. Live-Aktivitäten brauchen ebenfalls eine Widget-Erweiterung, daher optional und spät. |
| Nur einfache Berechtigungen; Funktionen wie Push, iCloud, HealthKit, WeatherKit sind nicht nutzbar | Kein Push, kein iCloud, kein WeatherKit. Nur Funktionen, die über `Info.plist` laufen. |
| Hintergrund-Standort | Funktioniert: `UIBackgroundModes = location` ist ein Info.plist-Eintrag, keine kostenpflichtige Berechtigung. |
| Kein Debugger am Gerät | In-App-**Diagnose**: Log-Datei (`OSLog` + eigene Datei), Rohdaten-Aufzeichnung, Akku-Protokoll, alles exportierbar. So kommen echte Daten zurück auf den Mac. |

Alles, was nur am Gerät stimmt (Hintergrundverhalten, Akku, Signatur-Ablauf), wird im Code mit
`DEVICE-VERIFY` markiert und beim ersten echten Skitag geprüft.

## 3. Funktionsumfang

### 3.1 Kern (MVP)

- **Skitag aufzeichnen** im Hintergrund: Start und Stopp per Knopf (Standard).
  Auto-Start/Auto-Stopp gibt es als Option in den Einstellungen (3.3), standardmäßig aus.
- **Live-Werte**: aktuelle Geschwindigkeit, Höchstgeschwindigkeit, Durchschnitt (nur in
  Abfahrten), Zeit gesamt / auf der Piste / im Lift / Pause, Strecke (Abfahrt und gesamt),
  Höhenmeter bergab und bergauf, aktuelle Höhe, maximale Höhe, Anzahl Abfahrten und Liftfahrten.
- **Segmentierung** des Tages in Abfahrt, Liftfahrt, Pause/Anstehen, Gehen/Sonstiges.
- **Jede Abfahrt einzeln** mit eigener Statistik: Dauer, Länge, Höhenmeter, Max/Ø-Speed,
  Gefälle, Start- und Zielhöhe, gefahrene Pisten.
- **Pisten-Zuordnung**: welche Pisten (Nummer, Name, Farbe) wurden wie oft gefahren,
  welche Lifte wie oft genommen.
- **Heatmap pro Abfahrt**: gefahrener Pfad auf der Karte, eingefärbt nach Geschwindigkeit,
  mit Markierung des schnellsten Punkts und Höhenprofil darunter.
- **Verlauf**: Liste aller Skitage, Tagesdetail, Saisonsummen.
- **Einstellungen** mit Akku-Profilen (Abschnitt 5.4).

### 3.2 Karte und Pistenplan (Ischgl)

- **Interaktive Offline-Karte** (MapLibre, Schummerung und 3D-Gelände, siehe 4.2): alle Pisten in Pistenfarbe
  (blau/rot/schwarz, Skirouten orange gestrichelt), alle Lifte mit Symbol nach Typ
  (Gondel, Sessel, Schlepper, Pendelbahn), Liftstationen, Hütten/Restaurants, Ortszentrum.
- **Antippen** einer Piste: Nummer, Name, Schwierigkeit, Länge, Höhenunterschied,
  wie oft selbst gefahren, beste Zeit, Höchstgeschwindigkeit darauf.
- **Antippen** eines Lifts: Name, Typ, Länge, Berg-/Talstation, Höhenunterschied,
  Fahrzeit, Kapazität (Personen/h, Sitze), wie oft selbst gefahren.
- **Eigene Abfahrten** als Ebene ein- und ausblendbar (heute, ausgewählter Tag, alle).
- **Eigene Position** und Blickrichtung (Kompass) nur wenn die Karte sichtbar ist.
- **Pistenplan**: das offizielle Pistenplan-Bild von Ischgl, offline gespeichert und mit
  Zoomen/Verschieben ansehbar. Es wird einmal per Skript heruntergeladen und in die App
  gepackt; die App kann es zusätzlich bei Netz aktualisieren (neue Saison). Das ist nur für
  die private Nutzung in Ordnung (siehe 4.3). Die interaktive Karte bleibt die Hauptansicht.

### 3.3 Eigene Feature-Vorschläge (in den Plan eingebaut)

Priorität A = bald nach dem MVP, B = später, C = Idee.

| Prio | Feature | Kurzbeschreibung |
|---|---|---|
| A | Auto-Pause | Pausen in Hütten werden automatisch erkannt und nicht als Fahrzeit gezählt. Immer aktiv. |
| A | Auto-Start / Auto-Stopp (Option, Standard aus) | Region-Überwachung (`CLMonitor`) um das Skigebiet: Betritt man es, fragt eine Mitteilung „Skitag starten?“ (oder startet direkt, einstellbar). Auto-Stopp am Abend nach langer Inaktivität im Tal. Braucht Standort „Immer“, wird erst beim Einschalten angefragt. |
| A | Daten-Export und Backup | Alle Skitage als Archivdatei sichern und wieder einlesen (wegen Neu-Signieren alle 7 Tage, siehe 2.1). |
| A | Diagnose | Log, Rohdaten-Aufzeichnung als `.skireplay`, Akku-Protokoll, exportierbar. |
| B | Live-Aktivität (Sperrbildschirm) | Geschwindigkeit, Abfahrten, Höhenmeter ohne Entsperren. Braucht eine Widget-Erweiterung (zählt beim kostenlosen Signieren als zusätzliche App-ID), daher später und optional. |
| A | Höhenprofil | Swift-Charts-Diagramm für Tag und Abfahrt, synchron zur Karte. |
| A | Persönliche Rekorde | Schnellste Abfahrt, höchste Geschwindigkeit, meiste Höhenmeter am Tag, längste Abfahrt, je Piste die Bestzeit. |
| A | Pisten-Sammlung | „Ischgl komplett“: Fortschritt, wie viele der Pisten man schon gefahren ist, Abzeichen (alle schwarzen, höchster Punkt, Samnaun-Abstecher). |
| A | Export | GPX-Export einer Abfahrt oder eines Tages, Teilen als Bild (Karte + Kennzahlen). |
| B | Tag-Replay | Animierte Wiedergabe des Tages auf der 3D-Karte. |
| B | Wartezeit-Schätzung | Zeit an der Talstation vor jeder Liftfahrt, Statistik je Lift. |
| B | Sturz-Erkennung | Kurzer Beschleunigungsspitzenwert, danach Stillstand: lokale Mitteilung „Alles okay?“. Nur Hinweis, kein Notruf-Ersatz. |
| B | Wetter und Schnee | Open-Meteo (kostenlos, ohne Schlüssel), bei Netz geladen und offline zwischengespeichert. |
| B | App Intents | „Skitag starten“, „Skitag beenden“ über Siri und Kurzbefehle (iPhone 14 hat keinen Action Button). Läuft ohne Erweiterung. |
| C | Widgets | Home-Bildschirm: letzte Tageswerte, Saisonsummen. Braucht Erweiterung + App-Group, beim kostenlosen Signieren unsicher. |
| C | Technik-Analyse | Kurven zählen, Kurvenradius, Carving-Schätzung aus dem Gyroskop. |
| C | Freunde/Gruppe | Positionen teilen am Berg (braucht Server, Datenschutz). |
| C | Apple Watch | Eigene Watch-App, Pulsdaten. |
| C | Weitere Skigebiete | Über die Skigebiets-Pakete (Abschnitt 4) fast ohne Code. |

## 4. Datenquellen und Lizenzen

### 4.1 Pisten und Lifte: OpenStreetMap über OpenSkiMap

- **OpenSkiMap** bereitet OSM-Wintersportdaten weltweit auf und stellt täglich aktualisierte
  GeoJSON-Dateien bereit (geprüft am 5.12.2026, alle drei liefern HTTP 200):
  - `https://tiles.openskimap.org/geojson/ski_areas.geojson`
  - `https://tiles.openskimap.org/geojson/runs.geojson`
  - `https://tiles.openskimap.org/geojson/lifts.geojson`
  Diese Dateien enthalten bereits die Zuordnung Piste/Lift → Skigebiet und abgeleitete Werte
  (unter anderem Höhenangaben), was die Arbeit stark vereinfacht.
- Alternativ direkt aus OSM per **Overpass API** (`piste:type=downhill`, `piste:difficulty`,
  `piste:ref`/`ref`, `name`, `aerialway=*` mit `aerialway:capacity`, `aerialway:duration`,
  `aerialway:occupancy`, `aerialway:heating`, `aerialway:bubble`).
- **Lizenz**: ODbL 1.0. Pflicht ist die sichtbare Nennung
  „Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap“ in der App
  (Karte und Info-Bildschirm). Eine öffentlich verteilte, veränderte *Datenbank* müsste
  wieder unter ODbL stehen. Für die App mit eingebautem Datenpaket heißt das:
  Datenpaket mit Quellenangabe und Lizenzhinweis ausliefern.
- **Vorgehen**: Ein Skript in `Tools/` lädt die Daten, schneidet die Silvretta Arena aus
  (Skigebiets-ID bzw. Umgrenzungsrechteck ca. 46.92–47.03 N, 10.17–10.37 O, inkl. Samnaun),
  vereinfacht die Geometrie, berechnet fehlende Werte (Länge, Höhenunterschied) und schreibt
  ein kompaktes **Skigebiets-Paket** in die App-Ressourcen. Zur Laufzeit gibt es keinen
  Netzabruf, die App kann das Paket aber später optional aktualisieren.
- **Qualitätsprüfung** (Phase 3): Für Ischgl prüfen, ob alle Pisten Nummern und
  Schwierigkeit haben und alle Lifte vollständig sind. Fehlendes im Paket über eine kleine
  Korrekturdatei (`overrides.json`) ergänzen, nicht im Code.

### 4.2 Basiskarte und Gelände: MapLibre Native, komplett offline

Weil die Karte ohne Netz funktionieren muss, scheidet Apple MapKit als Basiskarte aus (kein
steuerbarer Offline-Modus). Stattdessen:

- **Kartenbibliothek: MapLibre Native iOS** (Open Source, BSD-Lizenz, Swift Package
  `maplibre-gl-native-distribution`). Eigener dünner SwiftUI-Wrapper (`UIViewRepresentable`
  um `MLNMapView`), keine weitere Bibliothek. Das ist die einzige externe Abhängigkeit.
- **Basiskarte offline**: Vektorkacheln als **PMTiles**-Datei nur für die Silvretta Arena,
  ausgeschnitten aus dem Protomaps-Basemap-Build (OSM-Daten, ODbL) mit dem `pmtiles`-
  Kommandozeilenwerkzeug (`pmtiles extract … --bbox=10.17,46.92,10.37,47.03 --maxzoom=16`).
  MapLibre Native liest `pmtiles://` direkt. Erwartete Größe: einige zehn MB.
- **Gelände offline**: Höhenkacheln (Terrarium-Kodierung) von **Mapterhorn** (Copernicus GLO-30,
  für die Schweiz swissALTI3D), ebenfalls als PMTiles-Ausschnitt. Daraus Schummerung (Hillshade),
  Höhenlinien und optional 3D-Gelände.
- **Schriften und Symbole** (Glyphen, Sprites) liegen im App-Paket, kein Abruf aus dem Netz.
- **Pisten, Lifte, POIs, eigene Tracks** als GeoJSON-Ebenen über der Basiskarte, mit
  datengesteuertem Stil (Farbe je Schwierigkeit, Liftsymbol je Typ).
- **Heatmap**: der Track wird in kurze Abschnitte mit Geschwindigkeitswert zerlegt und per
  datengesteuerter Linienfarbe gezeichnet (alternativ `line-gradient`).
- **Kartenpaket je Skigebiet**: `basemap.pmtiles`, `terrain.pmtiles`, `style.json` liegen im
  Skigebiets-Ordner, erzeugt von `Tools/fetch_resort.py`. Beim ersten Start werden die
  PMTiles-Dateien ggf. aus dem App-Paket nach Application Support kopiert, falls MapLibre
  auf iOS keine Byte-Range-Zugriffe auf Paketdateien kann (im Simulator prüfbar, Phase 3).
- **Satellitenbild** offline ist mit freien Lizenzen schwierig, daher erst einmal nicht.
- Die Karte bleibt hinter dem Protokoll `MapRenderer` gekapselt, so dass sich der Anbieter
  später austauschen lässt, ohne Features umzubauen.

### 4.3 Offizieller Pistenplan, Liftstatus

- Der Pistenplan von ischgl.com (Silvrettaseilbahn AG) ist urheberrechtlich geschützt.
  Greg nutzt die App nur privat; dafür wird das Bild per `Tools/fetch_pistenplan.sh` geladen
  und in die App gepackt, damit es offline verfügbar ist. **Würde die App jemals veröffentlicht,
  muss das Bild raus** (oder eine Erlaubnis eingeholt werden). In der App steht die Quelle.
- Einen öffentlichen, dokumentierten Liftstatus-Endpunkt gibt es nach meiner Recherche nicht.
  Webseiten auslesen (Scraping) ist fehleranfällig und rechtlich heikel, daher erst einmal nicht.
  Die Architektur hat dafür eine leere `LiveStatusSource`-Schnittstelle.

### 4.4 Wetter, Höhe, Sonstiges

- **Wetter/Schnee**: Open-Meteo (CC BY 4.0, ohne Schlüssel). WeatherKit geht ohne
  bezahltes Entwicklerprogramm nicht.
- **Höhe**: Barometer (relativ, sehr genau) plus GPS-Höhe; für das Datenpaket liefert
  OpenSkiMap bereits Höhenwerte. Optional ein digitales Höhenmodell (Copernicus DEM 30 m)
  im Werkzeug-Skript, nicht in der App.

## 5. Tracking, Sensoren und Akku

### 5.1 Sensoren und ihr Nutzen

| Sensor | API | Wofür | Kosten |
|---|---|---|---|
| GPS | `CLLocationManager` / `CLLocationUpdate.liveUpdates` | Position, Geschwindigkeit (Doppler, `speed` + `speedAccuracy`), Strecke | Hoch, größter Hebel |
| Barometer | `CMAltimeter` (relative und absolute Höhe) | Höhenmeter, Steigen vs. Fallen, Lift-Erkennung; absolute Höhe (seit 8.12.2026) als Bezug statt GPS-Höhe | Sehr niedrig |
| Aktivität | `CMMotionActivityManager` (Bewegungs-Coprozessor) | Stillstand, Gehen, Fahrzeug-ähnlich | Sehr niedrig |
| Beschleunigung + Gyroskop | `CMMotionManager` / `CMDeviceMotion` | Kurven, Vibrationen (Fahrt vs. Lift), Sturz, Glättung der Geschwindigkeit zwischen GPS-Punkten | Mittel, nur bei Bedarf und niedriger Rate (10–25 Hz) |
| Magnetometer | `CLHeading` / `CMDeviceMotion` mit Magnetfeld-Referenz | Kompass und Blickrichtung auf der Karte | Nur im Vordergrund, wenn die Karte offen ist |

Ehrliche Einschätzung: GPS plus Barometer liefern 90 % des Ergebnisses. Bewegungssensoren
verbessern die Lift-/Abfahrt-Erkennung, sparen Akku (GPS kann bei Stillstand und im Lift
gedrosselt werden) und ermöglichen Kurven- und Sturzerkennung. Das Magnetometer bringt fürs
Tracking wenig und läuft deshalb nie im Hintergrund.

### 5.2 Sensorfusion

- **Höhe**: Komplementärfilter bzw. 1D-Kalman: Barometer liefert die feine relative Änderung,
  GPS-Höhe (gewichtet nach `verticalAccuracy`) und bekannte Höhen der Liftstationen korrigieren
  langsam die Drift. Ergebnis: saubere Höhenmeter ohne GPS-Zacken.
- **Geschwindigkeit**: GPS-Dopplergeschwindigkeit als Hauptquelle (deutlich genauer als
  Strecke/Zeit). Kalman-Filter mit Beschleunigung in Fahrtrichtung als Vorhersage zwischen
  GPS-Punkten. Höchstgeschwindigkeit nur aus Punkten mit guter `speedAccuracy`, Plausibilitäts-
  prüfung (maximale Beschleunigung, Ausreißer über ~140 km/h verwerfen, mindestens 2–3
  aufeinanderfolgende Punkte über dem Wert).
- **Position**: Ausreißer verwerfen (`horizontalAccuracy` zu groß, Sprung physikalisch
  unmöglich), leichte Glättung; im Lift auf die bekannte Liftlinie „einrasten“ (Map-Matching),
  wodurch das GPS dort grob sein darf.

### 5.3 Segmentierung (Lift / Abfahrt / Pause)

Zustandsautomat mit Hysterese, regelbasiert (keine KI nötig, später erweiterbar):

- **Liftfahrt**: anhaltender Höhengewinn (Barometer, z. B. > 0,5 m/s über 30 s), wenig
  Körperbewegung, gleichmäßige Geschwindigkeit, Position nahe einer bekannten Liftlinie.
  Welcher Lift: Start nahe Talstation, Ende nahe Bergstation, Richtung entlang der Linie.
- **Abfahrt**: Höhenverlust, Geschwindigkeit über Schwelle, Vibrationen/Kurven im Gyroskop.
  Kurze Gegenanstiege (Ziehwege, Gegenhänge) und Stopps unter ~2 min beenden die Abfahrt nicht.
- **Pause/Anstehen**: Stillstand laut Bewegungs-Coprozessor oder Geschwindigkeit nahe 0.
  Anstehen = Pause direkt vor einer Liftfahrt an der Talstation.
- **Nachbearbeitung**: Phantom-Abfahrten (zu kurz, zu wenig Höhenmeter) verwerfen,
  Anstehzeit vom Abfahrtsende abschneiden, benachbarte gleiche Segmente zusammenführen.
- **Pisten-Zuordnung**: eine Abfahrt wird in Abschnitte je Piste geteilt. Für jeden Punkt die
  nächstgelegenen Pisten in einem Puffer (ca. 25–40 m, je nach GPS-Genauigkeit) suchen, dann per
  Hidden-Markov-Modell / Viterbi den plausibelsten Pistenverlauf bestimmen (Pistenwechsel nur
  an Verbindungsstellen). Eine Piste zählt als „gefahren“, wenn ein ausreichender Anteil ihrer
  Länge abgedeckt ist. Räumlicher Index (Raster) für schnelle Suche.
- Alle Schwellwerte stehen gesammelt in `TrackingTuning` und sind in Tests einstellbar.

### 5.4 Akku-Strategie

Der größte Verbraucher ist GPS, danach Bildschirm/Karte und Netzwerk. Maßnahmen:

1. **Adaptive GPS-Steuerung** (`PowerPolicy`), abhängig vom erkannten Zustand:
   - *Abfahrt*: hohe Genauigkeit, `distanceFilter` klein (Profil-abhängig 3–10 m).
   - *Lift*: Genauigkeit `kCLLocationAccuracyHundredMeters`, großer `distanceFilter`; die Strecke
     kommt aus der bekannten Liftlinie, die Höhe aus dem Barometer.
   - *Pause/Stillstand*: GPS auf Minimum; Wiederaufnahme ausgelöst durch Bewegungs-Coprozessor
     oder Barometer (beide fast stromlos).
   - *Außerhalb des Skigebiets*: Tracking aus, nur Region-Überwachung (Auto-Start).
2. **Niedrige Sensorraten**, Bewegungssensoren nur im Profil „Präzise“ dauerhaft, sonst nur
   kurzzeitig zur Bestätigung von Zustandswechseln.
3. **Nichts Unnötiges im Hintergrund**: keine UI-Aktualisierung, keine Kartenberechnung, kein
   Netzwerk. Die Tracking-Engine läuft unabhängig von SwiftUI; Ansichten lesen nur, wenn sichtbar.
4. **Gebündeltes Speichern**: Trackpunkte im Speicher puffern und z. B. alle 60 s bzw. bei
   Segmentende als kompakter Block in SwiftData schreiben.
5. **Live-Aktivität sparsam** aktualisieren.
6. **Karte im Vordergrund**: 3D-Gelände und Kompass nur, solange die Karte offen ist.

**Akku-Profile in den Einstellungen**:

| Profil | GPS Abfahrt | GPS Lift/Pause | Bewegungssensoren | Gedacht für |
|---|---|---|---|---|
| Akku-Sparer | ~10 m Genauigkeit, distanceFilter 10–15 m | stark gedrosselt | nur Bewegungs-Coprozessor | Ganzer Tag, alter Akku, Kälte |
| Ausgewogen (Standard) | beste Genauigkeit, 5 m | gedrosselt | kurz zur Bestätigung | Normaler Skitag |
| Präzise | beste Genauigkeit, jede Messung | normal | dauerhaft 25 Hz | Heatmap-Details, Technik-Analyse |
| Benutzerdefiniert | einstellbar | einstellbar | einstellbar | Ausprobieren |

Zusätzliche Schalter: Auto-Start, Auto-Pause, „GPS im Lift drosseln“, Live-Aktivität an/aus,
Anzeige des geschätzten Verbrauchs pro Stunde (aus `UIDevice.batteryLevel` während echter
Tage gemessen und je Profil gemittelt).

### 5.5 Hintergrund-Ausführung

- Capability **Background Modes → Location updates**; Info.plist-Texte für
  „Beim Verwenden“ und „Immer“ (Auto-Start) sowie Bewegungsdaten (`NSMotionUsageDescription`).
- Standard ist manueller Start; die Berechtigung „Beim Verwenden“ reicht dafür. „Immer“ wird
  erst angefragt, wenn Greg den Auto-Start einschaltet.
- Start nur im Vordergrund: dabei `CLBackgroundActivitySession` anlegen (zeigt den blauen
  Hinweis und erlaubt Updates im Hintergrund, auch ohne „Immer“-Berechtigung) und
  `CLServiceSession` für die Berechtigungsziele.
- Wiederherstellung nach Beendigung durch das System: beim Neustart im Hintergrund die Session
  sofort wieder aufnehmen und aus dem gespeicherten Zustand weitermachen (Absturz-/Neustartfest).
- **Offene technische Frage, nur am Gerät klärbar**: ob `CLLocationUpdate.liveUpdates`
  (automatisches Pausieren bei Stillstand, aber kaum einstellbar) oder der klassische
  `CLLocationManager` (Genauigkeit und `distanceFilter` einstellbar) über den Tag sparsamer ist.
  Deshalb sind beide hinter `LocationSource` gekapselt; Standard ist der `CLLocationManager`,
  weil nur er die Akku-Profile wirklich umsetzt.
- Kein HealthKit (Greg möchte kein Apple Health, und mit kostenloser Signatur ist die
  Berechtigung ohnehin nicht verfügbar).

## 6. Architektur

### 6.1 Schichten

```
Features (SwiftUI-Bildschirme)      Today · History · RunDetail · Map · PisteMap · Stats · Settings
        │  lesen nur über ViewModels/Stores
Services (App-Logik, @Observable)   TrackingService · HistoryStore · ResortStore · SettingsStore
        │
Core (UI-frei, gut testbar)         Domain · Tracking · Analysis · ResortData · Sensors(Protokolle)
        │
Infrastructure (Apple-Frameworks)   LiveSensors (CoreLocation/CoreMotion) · Persistence (SwiftData)
                                    · MapRendering (MapLibre, offline) · Replay (Simulator/Tests)
```

Regeln:
- `Core` importiert kein SwiftUI, kein SwiftData und keine Kartenbibliothek (MapLibre/MapKit). Eigene Typen wie
  `GeoPoint`, `TrackSample`, `Segment` statt `CLLocation`, damit alles mit reinen Daten
  testbar ist.
- Features kennen sich gegenseitig nicht. Navigation läuft über einen `AppRouter` mit
  Routen-Enum.
- Abhängigkeiten werden über einen `AppEnvironment`-Container in `App/` zusammengesteckt
  (Live, Replay oder Preview-Variante).

### 6.2 Datenfluss beim Tracking

```
SensorHub (AsyncStreams: Location, Altitude, Activity, Motion)
   → TrackingEngine (eigener actor, im Hintergrund)
       → Filter (Ausreißer) → Fusion (Höhe, Speed)
       → SegmentDetector (Zustandsautomat) ──► PowerPolicy ──► SensorHub (Raten anpassen)
       → MetricsPipeline (registrierte MetricCalculator)
       → LiveState (gedrosselt zum MainActor, nur wenn UI sichtbar)
       → Recorder (Puffer → SwiftData, blockweise)
   → bei Segmentende: MapMatcher (Piste/Lift zuordnen) → Run / LiftRide speichern
```

### 6.3 Erweiterungspunkte (damit Neues einfach dazukommt)

| Neu hinzufügen | So geht es |
|---|---|
| Skigebiet | Neuer Ordner `Resources/Resorts/<id>/` mit `manifest.json`, `runs.geojson`, `lifts.geojson`, optional `pois.geojson`, `overrides.json`. Kein Code. |
| Kennzahl (z. B. Kurvenanzahl) | Neuer Typ, der `MetricCalculator` erfüllt, in `MetricRegistry` eintragen. Ergebnis landet automatisch in Tag/Abfahrt-Statistik. |
| Sensor | Neue Quelle, die das passende Protokoll erfüllt, im `SensorHub` registrieren. Live- und Replay-Variante. |
| Bildschirm/Tab | Neuer Ordner in `Features/`, Eintrag im `AppTab`-Register und ggf. eine `AppRoute`. |
| Kartenebene | Neuer `MapLayer` (Pisten, Lifte, Tracks, Heatmap, POIs sind alle Ebenen). |
| Kartenanbieter | Neue Implementierung von `MapRenderer` (Standard: MapLibre). |
| Export-Format | Neuer `TrackExporter` (GPX, Bild, später FIT/KML). |
| Live-Daten (Liftstatus, Wetter) | Implementierung von `LiveStatusSource` / `WeatherSource`. |

### 6.4 Datenmodell

Fachliche Typen (`Core/Domain`, reine Structs):
- `SkiDay` (Datum, Skigebiet, Zeitraum, Summen)
- `Segment` (Art: run / lift / pause / queue / walk / other, Zeitraum, Statistik)
- `Run` (Abfahrt: Abschnitte je Piste, Kennzahlen), `LiftRide` (Lift-ID, Dauer, Wartezeit)
- `TrackSample` (Zeit, Breite, Länge, fusionierte Höhe, Speed, Genauigkeiten, optional
  Kurs und Bewegungswerte)
- `Resort`, `Piste` (ID, Nummer, Name, Schwierigkeit, Geometrie, Länge, Höhen), `Lift`
  (ID, Name, Typ, Geometrie, Stationen, Kapazität, Fahrzeit, Sitze)

SwiftData (`Infrastructure/Persistence`):
- `SkiDayRecord`, `SegmentRecord`, `RunRecord`, `LiftRideRecord`, `PersonalRecord`.
- **Trackpunkte nicht als einzelne SwiftData-Objekte** (ein Tag hat 10.000+ Punkte):
  stattdessen `TrackChunkRecord` mit binär kodierten Punkten
  (`@Attribute(.externalStorage) var payload: Data`), ein Chunk je Segment bzw. je Minute.
- Schema von Anfang an mit `VersionedSchema` und `SchemaMigrationPlan`, damit spätere
  Änderungen keine Daten verlieren.
- Zugriff nur über Repositories (`DayRepository`, `RunRepository`), nie direkt aus Views
  schreiben. Das Vorlage-`Item` wird in Phase 0 entfernt.

### 6.5 Ordnerstruktur

```
Skitracker/                           (Repo-Wurzel)
├── CLAUDE.md
├── Docs/PLAN.md                      (dieses Dokument)
├── Tools/                            (Skripte außerhalb des App-Targets)
│   ├── fetch_resort.py               (OpenSkiMap/OSM + PMTiles-Ausschnitte → Skigebiets-Paket)
│   ├── fetch_pistenplan.sh           (offizielles Pistenplan-Bild, nur private Nutzung)
│   ├── build_ipa.sh                  (unsigniertes IPA für Sideloadly)
│   └── make_replay.py                (synthetische Skitage aus Pisten/Liften erzeugen)
├── Skitracker/                       (App-Target, ordnersynchronisiert)
│   ├── App/                          SkitrackerApp, AppEnvironment, AppRouter, AppTab, RootView
│   ├── Core/
│   │   ├── Domain/                   reine Modelle
│   │   ├── Geo/                      Geometrie, Distanzen, räumlicher Index, Polylinien
│   │   ├── Sensors/                  SensorEvent, Protokoll SensorSource, SensorHub, LocationConfiguration
│   │   ├── Tracking/                 TrackingEngine, Filter, Fusion, SegmentDetector, PowerPolicy, TrackingTuning
│   │   ├── Analysis/                 MetricCalculator, MetricRegistry, Statistiken, Rekorde
│   │   └── ResortData/               Resort-Paket laden, GeoJSON-Decoder, MapMatcher
│   ├── Infrastructure/
│   │   ├── LiveSensors/              CoreLocation-/CoreMotion-Implementierungen
│   │   ├── Replay/                   Replay-Quellen, Replay-Dateiformat
│   │   ├── Persistence/              SwiftData-Schema, Migrationen, Repositories
│   │   ├── MapRendering/             MapLibre-Wrapper, Stil, Ebenen, Heatmap
│   │   ├── System/                   Mitteilungen, Signatur-Ablauf, Diagnose-Log
│   │   └── Backup/                   Export/Import aller Daten
│   ├── Services/                     TrackingService, HistoryStore, ResortStore, SettingsStore
│   ├── Features/
│   │   ├── Today/   History/   RunDetail/   Map/   PisteMap/   Stats/   Settings/   Debug/
│   ├── DesignSystem/                 Farben (Pisten, Speed-Skala), Komponenten, Formatierer
│   └── Resources/
│       ├── Resorts/ischgl/           manifest.json, runs.geojson, lifts.geojson, basemap.pmtiles,
│       │                             terrain.pmtiles, style.json, pistenplan.jpg, LICENSE.txt
│       ├── MapAssets/                Glyphen (Schriften) und Sprites für MapLibre
│       ├── Replays/                  *.skireplay (Testtage)
│       └── Localizable.xcstrings
├── SkitrackerTests/                  Swift Testing, nach Core-Modulen gegliedert, Fixtures
└── SkitrackerUITests/
```

Hinweis: `CLAUDE.md`, `Docs/` und `Tools/` liegen bewusst **außerhalb** des Ordners
`Skitracker/`, sonst würden sie wegen der Ordnersynchronisierung ins App-Paket kopiert.

Später kann `Core/` ohne Umbau in ein lokales Swift Package (`SkiCore`) verschoben werden,
weil es keine UI-Abhängigkeiten hat.

### 6.6 Bildschirme (Tabs)

1. **Heute**: großer Start/Stopp-Knopf, Live-Werte, aktuelles Segment, Mini-Karte, Abfahrtsliste des Tages.
2. **Karte**: interaktive Ischgl-Karte mit Ebenen-Schalter, Pisten-/Lift-Details, eigene Tracks.
3. **Verlauf**: Skitage → Tagesdetail (Zeitleiste, Karte, Höhenprofil) → Abfahrtsdetail (Heatmap, Kennzahlen).
4. **Statistik**: Pisten-Rangliste (wie oft gefahren), Lifte, Rekorde, Saison, Pisten-Sammlung.
5. **Einstellungen** (oder über ein Zahnrad): Akku-Profile, Auto-Start, Einheiten, Datenquellen/Lizenzen, Debug-Bereich (Replay starten, Sensor-Rohdaten, Tuning-Werte) nur in Debug-Builds.

Pistenplan (offizielles Bild, offline, zoombar) als eigene Ansicht innerhalb der Karte (Umschalter „Karte / Pistenplan“).

## 7. Umsetzungsphasen

Jede Phase endet mit: Build grün, Tests grün, im Simulator per Replay geprüft, Commit.

**Phase 0 – Fundament** ✅ erledigt am 5.12.2026
- Ordnerstruktur anlegen, Vorlage `Item` entfernen, `AppEnvironment`, Tab-Gerüst.
- Info.plist-Texte, Background Mode Location, Berechtigungs-Ablauf.
- Domain-Typen, Geo-Hilfen, Replay-Dateiformat und Replay-Quellen, Debug-Bildschirm.
- `Tools/make_replay.py` mit einem ersten synthetischen Tag.
- `Tools/build_ipa.sh` und einmal prüfen, dass ein unsigniertes IPA entsteht.
- Fertig, wenn: App startet im Simulator, Replay lässt Live-Daten im Debug-Bildschirm laufen,
  und Greg kann das IPA unter Windows signieren und installieren (erster Gerätetest).

**Phase 1 – Tracking MVP** ✅ erledigt am 5.12.2026
- `LocationSource`/`AltitudeSource`/`ActivitySource` live + replay, `SensorHub`.
- `TrackingEngine` mit Filter, Höhen- und Speed-Fusion, Grundkennzahlen.
- Persistenz (Schema V1, Chunks), Heute-Bildschirm, Hintergrundbetrieb, Export/Backup, Diagnose-Log.
- Fertig, wenn: ein Replay-Tag ergibt korrekte Summen (Unit-Test mit Sollwerten).

**Phase 2 – Lift/Abfahrt-Erkennung** ✅ erledigt am 5.12.2026
- `SegmentDetector`, Nachbearbeitung, Abfahrts- und Liftfahrtsstatistik, Verlauf-Bildschirme.
- Fertig, wenn: Replay-Tage mit bekannter Anzahl Abfahrten/Liftfahrten exakt erkannt werden,
  auch mit Pausen, Ziehwegen und GPS-Ausreißern.
- Umgesetzt: Abschnitte als JSON-Cache am Tag statt eigener `RunRecord`/`LiftRideRecord`-Tabellen
  (aus den Punkten jederzeit neu berechenbar). Bewegungssensoren (Gyro) für die Erkennung erst,
  wenn echte Daten zeigen, dass Barometer + GPS nicht reichen.

**Phase 3 – Ischgl-Daten und Karte** ✅ (5.12.2026; Abweichungen: eigener PMTiles-Extraktor statt `pmtiles`-CLI, Pistenplan als PDF von samnaun.ch, Gelände nur bis Zoom 12, im Simulator ohne Metal vereinfachte Karte)
- `Tools/fetch_resort.py`, Datenpaket Ischgl (GeoJSON + Basiskarte und Gelände als PMTiles),
  Qualitätsprüfung, Lizenzhinweis.
- MapLibre einbinden (einzige externe Abhängigkeit), Offline-Stil, Kartenebenen
  Pisten/Lifte/POIs, Detailblätter, eigene Tracks. Im Flugmodus prüfen.
- Pistenplan-Bild (offline, zoombar).
- `MapMatcher`: Abfahrt → Pisten, Liftfahrt → Lift. Statistik „welche Piste wie oft“.

**Phase 4 – Heatmap und Analyse** ✅ (5.12.2026; Bestwerte je Piste als Höchst- und bestes Ø-Tempo statt Bestzeit, da Abfahrten selten eine ganze Piste abdecken)
- Gradient-Heatmap pro Abfahrt, Speed-Legende, schnellster Punkt, Höhenprofil (Swift Charts),
  Rekorde, Pisten-Sammlung.

**Phase 5 – Akku und Automatik** ✅ (6.12.2026; zusätzlich Stand-Punkte aus dem Barometer, damit die Erkennung mit gedrosseltem GPS stimmt)
- `PowerPolicy` mit Profilen, Einstellungen, Auto-Pause, optionaler Auto-Start per Region (Standard aus), Neustartfestigkeit.
- Test im Simulator: Replay prüft, dass die Policy die richtigen Raten setzt (Verbrauch selbst
  nur am Gerät messbar).

**Phase 6 – Komfort** ✅ (6.12.2026; GPX-Export auf Gregs Wunsch weggelassen)
- ~~GPX-Export~~, Teilen-Bild, App Intents (Siri/Kurzbefehle), Tag-Replay, Hinweis auf Signatur-Ablauf.

**Phase 7+ – Erweiterungen** ✅ teilweise (6.12.2026: Wetter, Wartezeiten aus eigenen Daten, Sturz-Hinweis, Technik-Analyse; weitere Skigebiete auf Gregs Wunsch vorerst nicht; Widgets offen)
- Wetter, Wartezeiten, Sturz-Hinweis, Technik-Analyse, weitere Skigebiete,
  Live-Aktivität und Widgets (nur wenn das kostenlose Signieren mit Erweiterungen klappt).

## 8. Qualität und Tests

- **Swift Testing** (`@Test`, `#expect`) für alle Core-Module.
- **Golden-Tests**: Replay-Dateien in `SkitrackerTests/Fixtures` mit erwarteten Ergebnissen
  (Anzahl Abfahrten, Höhenmeter ±2 %, Pisten-Zuordnung).
- **Eigenschaftstests** für Filter (z. B. Höchstgeschwindigkeit ändert sich nicht durch
  einzelne Ausreißer).
- **Previews** für jeden Bildschirm mit Beispieldaten (`AppEnvironment.preview`).
- **UI-Tests** nur für die Hauptabläufe (Tag starten/stoppen im Replay, Abfahrt öffnen).
- Leistung: Engine verarbeitet einen kompletten Replay-Tag in wenigen Sekunden.

## 9. Testen ohne iPhone

1. **Replay-Format** `.skireplay` (JSON Lines): je Zeile ein Ereignis mit Zeitstempel und Typ
   (location mit Höhe/Speed/Genauigkeiten, altitude, activity, motion). Replays laufen in
   Echtzeit oder beschleunigt (z. B. 60×) durch die echte Engine.
2. **Synthetische Tage** aus den echten Ischgl-Pisten und -Liften: Lift mit realistischer
   Geschwindigkeit hoch, Abfahrt mit variierender Geschwindigkeit und Kurven runter, dazu
   GPS-Rauschen, Ausreißer, Funklöcher, Pausen in Hütten, Anstehen.
3. **Keine vorhandenen echten Tracks** (Greg hat keine). Deshalb sind die synthetischen Tage
   die Hauptquelle. Ein GPX-Import-Werkzeug kommt trotzdem, falls später Tracks auftauchen.
4. **Xcode-Standortsimulation** (GPX in Xcode) nur für einfache Karten-/Berechtigungsprüfung,
   weil sie weder Höhe noch Zeitstempel unterstützt.
5. **Echtes Gerät**: unsigniertes IPA, unter Windows signiert (Abschnitt 2.1). Kein Debugger,
   daher die „Rohdaten-Aufzeichnung“ in der App: Sie speichert einen echten Tag als
   `.skireplay`, Greg exportiert sie über die Dateien-App auf den Mac, und sie wird zum
   Golden-Test. Schon ein Spaziergang oder eine Autofahrt mit Steigung liefert brauchbare Daten.

## 10. Risiken

| Risiko | Gegenmaßnahme |
|---|---|
| Kein Debugger am Gerät, Akkuverhalten unbekannt | Replay, konservative Standardwerte, Sideload-Tests mit Rohdaten-Aufzeichnung und Diagnose-Log |
| Signatur läuft nach 7 Tagen ab | Ablauf-Hinweis in der App, gleiche Bundle-ID beim Neu-Signieren, Export/Backup |
| Kartenpaket zu groß | Zoomstufe begrenzen, nur Gebiet der Silvretta Arena ausschneiden |
| iOS beendet die App im Hintergrund | Neustartfeste Engine, Zustand laufend gespeichert, Session-Wiederaufnahme |
| OSM-Daten in Ischgl lückenhaft | Qualitätsprüfung, `overrides.json`, ggf. Korrekturen direkt in OSM eintragen |
| GPS in Steilhängen/Wäldern ungenau | Fusion mit Barometer, Map-Matching, Plausibilitätsfilter |
| Kälte reduziert Akku | Akku-Sparer-Profil, Hinweis bei niedrigem Akku, Tracking hat Vorrang vor Karte |
| Roaming in Samnaun | Keine Netzwerkpflicht beim Tracking, Datenpaket eingebaut |
| Antippen auf der MapLibre-Karte nur am iPhone prüfbar (Simulator ohne Metal) | Treffer rechnet `ElementPicker` selbst aus der Geometrie (getestet), eigener Tipp-Erkenner läuft parallel zu MapLibres Gesten; Fangradius 22 pt am Gerät prüfen |
| Absolute Höhe (`CMAltimeter`) springt beim Neukalibrieren | Seit 3.1 nur Startwert, bis 10 GPS-Fixes da sind; danach folgt der Barometer-Versatz dem GPS (0,3 %/s) |
| Barometer reagiert in der Tasche nicht (Spaziergang 20.12.: k ≈ 0) | `VerticalEstimator` prüft k gegen das GPS und schaltet auf GPS-Höhe; nachträgliche Prüfung des Tages. Schwellen nur synthetisch geprüft: Treppentest und Skitag (FUSION_PLAN Abschnitt 11, Punkte 10–13) |
| Lift-Erkennung ohne Barometer langsamer | GPS-Modus mit längeren Fenstern; Sensorstart nach dem Lift ~10–14 s später; am Berg messen |
| Stoß-Schwelle 1,5 g für den Sturz-Hinweis geschätzt | Nur im Profil „Präzise“, Rohdaten (`motion`) echter Tage auswerten, Wert im Sensor-Labor prüfen |
| Technik-Analyse (Aufkantwinkel aus v·ω, Sprünge aus freiem Fall) nur geschätzt; iPhone in der Tasche dreht anders als die Ski | Werte als „Schätzung“ beschriftet, Schwellwerte in `MotionTuning`; mit Rohdaten echter Abfahrten (und Video) prüfen, Akkuverbrauch des Gyroskops messen |
| Online-Weltkarte (OpenFreeMap) braucht Netz und ist ein fremder Dienst | Nur Anzeige, abschaltbar (Einstellungen → Karte); Ischgl, Alpenraum und Welt grob bleiben offline; Tracking nie betroffen |
| Pistenplan-Position: Panorama-Verzerrung | Thin-Plate-Spline durch 49 Liftstationen (Median-Fehler ~40 px von 5000); Passpunkte in `ischgl.pistenplan.json` nachbessern, falls am Berg daneben |
| Sensorfusion: Rauschwerte, Quaternion-Richtung, 100 Hz im Hintergrund, Rechenzeit am iPhone 14 (FUSION_PLAN) | Werte in `FusionTuning`, Richtung wird aus den Daten erkannt, Qualitätsmerkmale je Abfahrt, Checkliste `Docs/FUSION_PLAN.md` Abschnitt 11 |
| Schwunganalyse mit iPhone am Rumpf (Körperlage statt Kantwinkel) | Ehrliche Hinweise in der Ansicht; mit Video am Berg prüfen; Gegenprobe aus der Querkraft markiert unsichere Schwünge |
| Neustart durch iOS nach einem Abbruch (`RecordingGuard`, 4.7) | Protokoll prüfen („im Hintergrund durch iOS“); die Mitteilung nach 20 min kommt unabhängig davon. Keine Fehlmeldung in langen Pausen? |
| iOS hält die App in Lift oder Pause an (4.51: Mindestabstand rechnet die App, nicht iOS) | Erster Skitag: im Protokoll nach Lücken und „iOS hat den Standort angehalten“ sehen, Verbrauch in Pausen vergleichen |
| Mehr GPS-Punkte ohne Mindestabstand (4.7) kosten vielleicht Akku | Verbrauch je Profil in den Einstellungen mit den Werten vor 4.7 vergleichen |
| Tempo nach gemeldeter Genauigkeit (4.11) nur an synthetischen Replays gemessen | Tacho am Berg beobachten; „Tempo-Sprünge“ und Messung auf der Tafel |
| Kleine Auto-Start-Zonen (4.15): iOS meldet das Betreten nicht immer | Drehkreuze am Berg als zweite Chance; Protokoll, Zeile „Auto-Start: Zone …“ |
| Geländemodell stützt die GPS-Höhe (4.18), nur an synthetischen Tagen gemessen | Bekannte Höhen vergleichen (Idalp 2320 m, Greitspitz 2872 m) und Höhenmeter mit der Anzeige der Lifte |
| Aufwachen aus der Pause über den Ort (4.28): Zittern grober Ortungen in Hütten | Protokoll: Wie oft wechselt es in der Mittagspause auf „moving“? Mehr als alle 15 min wäre zu viel |
| Ansage im Lift (4.31) bei gesperrtem iPhone, mit Kopfhörern und Musik | Einschalten, zwei Abfahrten fahren: Kommt sie etwa 1 min nach dem Einsteigen, wird die Musik danach wieder laut? |
| Akku reicht bis (4.35): Kälte und Bildschirmzeit schwanken stark | Mittags die Vorhersage notieren und abends mit dem Stand vergleichen; Protokoll enthält den Akkustand alle 10 min |
| Restzeit im Lift (4.20) mit gedrosseltem GPS | Am Berg mit der Uhr vergleichen; verschwindet die Zeile oft, kommen im Lift zu wenige Punkte |
| Runde über neue Pisten (4.24) | Führt sie über Übergänge, die es wirklich gibt? Stellen notieren, an denen man schieben muss |
| „Auf der Karte“ (4.59): iOS zeigt das neue Pistenblatt nur, wenn das alte schon zu ist | Aus Berg, Vergleich und einem Tag im Verlauf ausprobieren; bleibt die Karte ohne Blatt, die Wartezeit in `TodayView` erhöhen |
| „Spitze am Hang“ (4.64) nimmt an, dass iOS waagrechtes Tempo meldet | Nach dem ersten Skitag „Spitze geprüft“ in steilen Abfahrten ansehen: Liegt das Tempo nach den Orten gleichauf, stimmt es; liegt es um 5 bis 8 % darunter, meldet iOS schon entlang des Hangs, dann den Wert entfernen |
| Grobe Orte bis 60 m (4.67) sind nur mit künstlich verschlechterten Replays geprüft | Einen Tag mit dem iPhone tief in der Jacke aufzeichnen: Stimmen Abfahrten und Lifte, wie viele Orte wurden verworfen? Sonst `maxCoarseAccuracy` senken |
| GPX anderer Apps (4.77): keine echte Datei von Slopes oder Ski Tracks geprüft, nur selbst erzeugte | Echte Datei übernehmen und Abfahrten, Strecke und Spitze mit der anderen App vergleichen |
| Sturz-Hinweis bei schlechtem GPS (4.79) nur am Mac mit nachgestellten Stürzen geprüft | Auf Fehlalarme achten, vor allem nach schnellem Abschwingen vor einer Hütte oder Tiefgarage; kommt einer, Protokoll des Tages schicken |
| MetricKit-Berichte bei selbst signierten Apps (4.8) | Nach zwei Tagen im Protokoll nach „[IOS]“ sehen |
| Rohdaten-Speicher (bis 16 MB pro Stunde Fahrt bei „Maximal“) | Nur in Technik/Maximal, Aufräumen nach `keepRawDays`, Löschen von Hand, Anzeige des Platzes |
| Lizenzen (Pistenplan, Daten) | OSM/ODbL-Daten mit Quellenangabe; offizielles Pistenplan-Bild nur für private Nutzung |

## 11. Entscheidungen von Greg (5.12.2026)

1. Kein bezahltes Entwicklerkonto: IPA exportieren und unter Windows signieren.
2. iPhone 14, kein Pro.
3. Die App muss offline funktionieren, auch die Karte: MapLibre mit Offline-Paket.
4. Pistenplan darf das Bild aus dem Internet sein; die interaktive Karte mit Pisten und Liften bleibt.
5. Tracking von Hand starten, automatischer Start als Option.
6. Kein Apple Health, Speicherung nur lokal.
7. Keine vorhandenen GPX-Tracks: Testdaten werden erzeugt.
8. (8.12.2026) Weltkarte gewünscht: offline Welt grob + Alpenraum + Ischgl, Details außerhalb online
   (OpenFreeMap, abschaltbar). Pistendaten weiterhin nur Ischgl.

Neue offene Fragen stehen in `CLAUDE.md`.

## 12. Quellen (Recherche 5.12.2026)

- OpenSkiMap Doku und Daten: https://openskimap.github.io/openskimap-docs/ · https://wiki.openstreetmap.org/wiki/OpenSkiMap
- OpenSkiData-Processor: https://github.com/russellporter/openskidata-processor
- OSM Piste Maps: https://wiki.openstreetmap.org/wiki/WikiProject_Piste_Maps
- Core Location Live Updates (WWDC23): https://developer.apple.com/videos/play/wwdc2023/10180
- CLServiceSession (WWDC24): https://developer.apple.com/videos/play/wwdc2024/10212/
- Effizienter Standortzugriff: https://developer.apple.com/documentation/xcode/accessing-the-device-s-location-efficiently
- Workout-Apps auf iOS (WWDC25): https://developer.apple.com/videos/play/wwdc2025/322
- Sideloadly FAQ (7 Tage, Grenzen): https://sideloadly.io/faq
- Grenzen kostenloser Apple-IDs: https://support.corellium.com/features/apps/sideloadly
- MapLibre iOS: https://maplibre.org/maplibre-native/docs/book/ios · PMTiles in MapLibre Native: https://maplibre.org/maplibre-native/android/examples/data/PMTiles/
- Mapterhorn Gelände: https://protomaps.com/blog/mapterhorn-terrain/
- GPX-Simulation (keine Höhe/Speed): https://developer.apple.com/forums/thread/95388
- MapLibre SwiftUI: https://github.com/maplibre/swiftui-dsl
- Ischgl Pistenplan: https://www.ischgl.com/de/winter/silvretta-arena/pistenplan · Anlagen: https://ischgl.com/en/silvrettaseilbahnag/winter/facilities-at-a-glance
- Ski-Aktivitätserkennung (Patent, Ansätze): https://patents.justia.com/patent/20190076063
