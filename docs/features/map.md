# Karte und Pistenplan

**Stand:** iOS ✅ seit 1.0 · Android ✅ seit 2.0, Restaurants, WCs und Kartenmenü seit 4.89, Blickrichtung und Mitdrehen seit 5.06 · Bergschattierung als Bild auf beiden seit 5.10

## Was es tut
Interaktive Offline-Karte mit Pisten, Liften, Gelände, eigenem Track und Standort; zusätzlich der offizielle Pistenplan.

## Verhalten
- MapLibre mit lokalem Stil: Basiskarte als PMTiles, Glyphen im Paket, kein Netzabruf.
- **Graue Bergschattierung** (seit 5.10, Gregs Wunsch vom 2.1.2027): nur rund um das Skigebiet, mit weichem Rand. Sie ist EIN fertiges Bild
  (`<id>.hillshade.webp` mit Ecken in `<id>.hillshade.json`, erzeugt mit `ios/Tools/make_hillshade.py`) und blendet unter Zoom 9,5 aus. Vorher kam sie aus
  den Höhenkacheln: harte Kanten, je Zoomstufe ein anderes Rechteck, manchmal nur halb geladen. `terrain.pmtiles` bleibt für Höhen und Sonne.
  Das Skigebiets-Paket hat keine eigene Grundfläche mehr (sonst ein weißes Rechteck ohne Wälder), und Flüsse sind Linien, keine Flächen.
- **Kompass der Karte** (seit 5.10): erscheint, sobald die Karte gedreht ist, rechts oben unter den Knöpfen und der Navigationsleiste. Antippen stellt Norden nach oben.
- **Kartenquellen** (seit 5.10, Gregs Wunsch) stehen nur unter Einstellungen → Quellen und Lizenzen, auf keiner Karte mehr.
  Grobe Weltkarte (`world` z0–5, `alps` z6–7); optional Online-Details außerhalb (OpenFreeMap, Einstellungen → Karte).
- Pisten in ihrer Farbe (schwarze Pisten mit hellem Rand), Lifte rosa.
- Standort mit Blickrichtung (Kegel, 70° breit); Knopf schaltet aus / folgen / mitdrehen. Verschieben beendet beides. Der Kompass misst nur, solange Karte oder Plan zu sehen ist.
- **Erster Ausschnitt** (seit 4.81): das ganze Skigebiet, bei einem Skitag die ganze Spur, jeweils im Teil der Karte, den die
  Tafel nicht verdeckt. Vorher lag die Mitte 2 km neben den Pisten, und die halbe Tagesspur war unter dem Blatt.
- **Seitenwechsel** (Android seit 4.94, Build 143.14): Die Karte auf „Heute“ bleibt beim Wechsel zu anderen Tabs und Seiten geladen und behält ihren
  Ausschnitt. Solange sie nicht zu sehen ist, ist sie angehalten (kein Zeichnen, kein Standort).
- Alle Karten verschieb- und zoombar, auch in Listen (Liste scrollt außerhalb der Karte).
- Antippen einer Piste/eines Lifts öffnet das Detailblatt (`element-detail.md`); Treffer per Abstand zur Linie
  (Radius 22 pt, Lift gewinnt bei ähnlichem Abstand).
- **Restaurants und WCs** (seit 4.89, `PlacePins`): runde Schildchen auf der Karte von „Heute“, Hütten/Restaurants tannengrün mit Besteck, WCs
  blau. Beide im Kartenmenü einzeln ein- und ausschaltbar (Standard an, gespeichert). Daten aus dem Skigebiets-Paket (`ischgl.pois.json`, nur Orte an der
  Piste), also offline; in OpenStreetMap stehen dort nur drei WCs. Schildchen 28 pt ab Zoom 13, bis Zoom 10 auf 60 % verkleinert, unter Zoom 9,5
  ausgeblendet; Namen der Hütten ab Zoom 12,5, wo Platz ist. Liegt ein WC höchstens 100 m neben einer gezeigten Hütte, steht es rechts neben ihr.
  Antippen (Schildchen + 8 pt, geht vor Piste und Lift) öffnet ein Blatt mit Name, „Hierhin navigieren“, nächster Piste mit Nummer (bis 200 m) und
  nächstem Lift (Station bis 400 m); das gewählte Schildchen bekommt einen Tinte-Rand. Auf dem Pistenplan sind Hütten schon aufgemalt, dort gibt es keine.
- **Karte bleibt bedienbar** (seit 4.54): Das Detailblatt öffnet sich halb (42 % der Höhe), dahinter lässt sich die Karte weiter
  verschieben und zoomen. Eine andere Piste antippen tauscht den Inhalt. Die Piste ist mit allen ihren Strängen hervorgehoben: dick in ihrer
  Farbe, weißer Saum, Tinte-Rand; auf dem Pistenplan ein Kobalt-Ring um die Nummer. Liegt sie unter dem Blatt oder außerhalb, rückt die
  Karte sie in den freien Teil. Im Höhenprofil gewählte Stellen erscheinen als Punkt auf der Karte. Tafel und Zahnrad sind so lange
  ausgeblendet. Sturz-Hinweis, Notfall-Seite, Tagesrückblick und ein Tab-Wechsel schließen das Blatt sofort. Aus Listen geöffnet bleibt es wie bisher.
  Seit 4.71 (Android: Pistenblatt dort seit 4.54, Platz dafür seit 4.71) auch auf der Karte eines Skitags im Verlauf: Das Tagesblatt wird dabei klein und danach wieder so groß wie vorher; Teilen, Korrigieren
  und Löschen schließen zuerst das Pistenblatt.
- Pistenplan: zoombares Bild mit eigenem Standort (Thin-Plate-Spline über Passpunkte) und Kompass. Ist man nicht auf dem Plan, fehlt nur der
  Standort-Knopf, einen Hinweis gibt es dazu nicht mehr (seit 4.83). Er öffnet immer in ganzer Höhe und mittig; ändert sich die Fläche (Vollbild),
  bleibt der Ausschnitt. Vorher stand er manchmal in voller Größe am oberen Rand, und man sah nur Himmel.
- **Kartenmenü** (seit 4.89): rechts steht nur noch ein Knopf. Antippen fährt eine Leiste nach unten aus: Standort, Restaurants, WCs, Sonne,
  Skitag wählen, Vollbild (Pistenplan: Standort, Sonne, Vollbild). Eingeschaltete Ebenen sind farbig gefüllt. Offen liegt sie über Tafel und Navigationsleiste
  und verschiebt nichts. Die Tafel ist solange klein und der Zeitregler der Sonne weg, damit das Menü nichts verdeckt (Android seit 4.90, iOS seit 4.93); danach ist beides wieder wie vorher. Wer die Tafel anfasst, schließt das Menü. Sie schließt sich mit dem Kreuz, beim Öffnen eines Blatts, bei Vollbild und beim Wechsel zwischen Karte und Pistenplan. Der Notfall-Knopf
  bleibt absichtlich daneben, damit er immer sofort erreichbar ist.
- Heller Verlauf unter der Statusleiste, damit Uhrzeit und Empfang auf der Karte lesbar bleiben (Android seit 4.90, iOS seit 4.93).
- **Knöpfe bis 4.88**: Standort, Sonne, Skitag wählen und Vollbild stehen rechts in einer gemeinsamen Leiste, oben nur Umschalter und
  Zahnrad, links Notfall und Sonnen-Hinweis. Eine hohe Tafel (große Schrift, kleines iPhone) wird scrollbar, und die Leiste zeigt nur die Knöpfe,
  die darüber ganz Platz haben (seit 4.85: erst fällt „Skitag wählen“ weg, dann Sonne, dann Standort; Vollbild bleibt immer, dort sind alle da).
  „Skitag starten“ bzw. „Skitag beenden“ bleibt immer sichtbar. Kein Maßstabsbalken.
- Seit iOS 4.0 liegen Karte und Pistenplan zusammen auf **Heute** (Umschalter oben links). Seit iOS 4.2 hat die
  Sonne wieder ihren eigenen Knopf (`sun.md`); ein Knopf wählt, welcher Skitag auf der Karte liegt. Geschlossene Pisten und Lifte sind auf der Karte blass (`resort-status.md`).
- Sonnige Pisten sind auf Karte und Pistenplan markiert (`sun.md`); auf dem Pistenplan öffnet Antippen einer
  Pistennummer das Detailblatt (Fangradius 30 pt).
- **Vollbild** (Knopf im Kartenmenü, auf Karte und Pistenplan; seit 4.94 ganz leer, Gregs Wunsch vom 28.12.2026): Die Karte reicht bis an alle
  Ränder, darüber liegt nur ein Kreuz oben rechts zum Schließen. Statusleiste, Tab-Leiste, Umschalter, Notfall-Knopf, Kartenmenü, Tafel,
  Navigationsleiste, Sonnen-Hinweis und Kompass sind weg; die Navi spricht weiter. Der Pistenplan füllt immer die ganze Fläche und
  lässt sich nicht kleiner zoomen oder über den Rand ziehen. Antippen von Pisten, Liften und Hütten geht weiter. Start und Ende eines Skitags
  und der Sturz-Hinweis beenden das Vollbild, auf Android auch die Zurück-Taste.
- Ohne GPU (Simulator/VM) vereinfachte schematische Karte.

## Referenz-Code
- iOS: `Features/Map/`, `Infrastructure/Map/MapStyle.swift`, `Core/Matching/ElementPicker.swift`, `Core/Matching/PlacePins.swift`,
  `Features/Map/PlaceSheet.swift`, `DesignSystem/MapMenu.swift`,
  `Core/Geo/PlanProjection.swift`, `Infrastructure/LiveSensors/LiveCompass.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/map/MapStyle.kt`, `core/.../core/map/PlacePins.kt`, `app/.../features/map/ResortMap.kt`, `app/.../features/map/PlaceViews.kt`, `app/.../features/mountain/MountainScreen.kt`, `core/.../core/geo/Compass.kt`, `app/.../infrastructure/HeadingSensor.kt`

## Plattform-Unterschiede
Blickrichtung auf Android: aus dem Drehvektor des Handys (Magnetsensor), flach gehalten zählt die Oberkante, aufrecht die Kamera hinten; ohne Magnetsensor fehlt der
Kegel, und „mitdrehen“ folgt nur. iOS nimmt dafür den Kompass des Systems. Android nutzt MapLibre Native Android mit demselben Stil und denselben PMTiles (`pmtiles://file://…`, beim ersten
Start aus den App-Daten kopiert). Der Standort-Knopf im Pistenplan (Android seit 4.93) vergrößert
den Plan mindestens dreifach und rückt den eigenen Standort in die Mitte. Während der Aufnahme bleiben fertige Stücke der Spur auf der Karte liegen, nur die letzten zwei Abschnitte kommen neu (auf beiden gleich).
