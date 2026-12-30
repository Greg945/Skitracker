# Sonne auf den Pisten

**Stand:** iOS ✅ seit 3.3 (Zeitregler seit 3.4, mit Wetter seit 5.03 Build 152) · Android ✅ seit 0.6 (Build 23, mit Wetter seit 4.94 Build 143.17)

## Was es tut
Zeigt auf Karte und Pistenplan, welche Pisten gerade in der Sonne liegen, und beim Antippen einer Piste, wann sie heute
sonnig ist.

## Verhalten
- **Karte (Heute):** breiter Strich in Mint unter den Pistenlinien, genau dort, wo gerade die Sonne scheint (auch nur ein
  Teil einer Piste). **Pistenplan:** Ring in Mint um die Nummer jeder Piste, die überwiegend sonnig ist.
- Runder Knopf mit Sonne (auf Karte und Pistenplan, in der Leiste rechts) schaltet beides ein und aus (Standard an, wird gespeichert).
- Hinweis oben links: „91 Pisten sonnig“; nach Sonnenuntergang „Sonne ist weg“; bei Wolken „Bewölkt“, bei Nebel „Nebel“.
- **Wetter** (Gregs Wunsch vom 31.12.2026): Bei Wolken oder Nebel verschwinden die Markierungen auf Karte und Pistenplan. Es gilt das Wetter
  am Berg für das ganze Skigebiet, ab Wettercode 3 („Bedeckt“); „Teilweise bewölkt“ zählt als sonnig. Für jetzt (± 30 min) zählt der Messwert, wenn
  er jünger als 2 h ist, sonst die nächstliegende Stunde der Vorhersage, wenn sie jünger als 12 h ist. Ohne brauchbares Wetter gilt nur die Rechnung.
  Solange Karte oder Plan sichtbar ist, wird das Wetter höchstens stündlich neu geladen.
- **Einstellung** „Sonnige Pisten mit Wetter“ (Daten und Karte, Standard an): aus = nur Sonnenstand und Bergschatten, ohne jeden Wolkenhinweis.
- **Zeitregler** (seit 3.4): Tippen auf den Hinweis öffnet einen Regler von Sonnenaufgang bis -untergang (heute, 5-min-Schritte).
  Karte und Plan zeigen sofort die Sonne zur gewählten Uhrzeit, der Hinweis „14:00 Uhr: 120 sonnig“, laut Vorhersage auch
  „14:00 Uhr: bewölkt“ oder „14:00 Uhr: Nebel“ (dann ohne Markierungen). Er startet bei der
  aktuellen Uhrzeit, nachts in der Mitte des Tages; auf der Karte klappt die Tafel ein. „Jetzt“, erneutes Tippen auf den
  Hinweis oder Ausschalten der Ebene schließt ihn. Die Auswahl gilt für Karte und Plan gemeinsam, wird nicht gespeichert und
  verfällt am nächsten Tag. Das Pistenblatt zeigt dann „Um 14:00 Uhr sonnig, noch bis 16:05 Uhr“ bzw.
  „Um 14:00 Uhr verdecken Wolken die Sonne“.
- Antippen einer Piste (Karte) bzw. einer Pistennummer (Plan, Fangradius 30 pt): im Kopf des Blatts
  „Sonnig 11:20–16:05 Uhr“, bei Unterbrechungen mehrere Zeiten; Abschnitt „Sonne heute“ mit aktuellem Zustand, Tagesbalken
  (Höhe = Anteil der Piste in der Sonne, Strich = jetzt), Sonnendauer und Anteil jetzt.
- **Sonnig** = mindestens 50 % der Länge aller Abschnitte mit derselben Nummer (`groupKey`, ohne Pistenflächen).
  Zeitraster 5 min; Sonnenzeiten und Lücken unter 10 min zählen nicht. Werte in `SunTuning`.
- Rechnung: Sonnenstand (Astronomical Almanac, mit Lichtbrechung) gegen den Berghorizont. Horizont je Pistenstück (höchstens 60 m)
  in 72 Richtungen bis 25 km, aus dem Offline-Gelände: 30-m-Raster im Skigebiet (Zoom 12), 150-m-Raster ringsum
  (Zoom 9, sonst 8, 7), 2 m Augenhöhe, Erdkrümmung berücksichtigt.
- Geht ganz ohne Netz, dann mit dem zuletzt geladenen Wetter. Die Sonnenzeiten und der Tagesbalken im Pistenblatt rechnen immer ohne Wolken;
  der Wolkenhinweis steht dort nur, wenn die Piste sonst in der Sonne läge (nachts und im Bergschatten nicht). Die Sonnendauer steht als „3 h 40 min“ (iOS 3.5 Build 29, Android 0.6 Build 24).
- Uhrzeiten und Kalendertag in Europe/Vienna, unabhängig von der Zeitzone des Geräts.
- Akku: Aufbau einmal je App-Start, danach alle 5 min neu, nur bei sichtbarer Karte bzw. sichtbarem Plan und im Vordergrund.

## Referenz-Code
- iOS: `Core/Sun/`, `Services/SunService.swift`, `Features/Map/SunViews.swift`, Ebene „sun“ in `ResortMapView.swift`,
  Ringe und Antippen in `PistePlanView.swift`, Nummern: `labels` in `ischgl.pistenplan.json`
- Android: `core/.../core/sun/` (`SolarPosition`, `SunExposure`, `SunService`, `SunText`), Ebene `sun-line` in
  `MapStyle`, `app/.../features/map/SunViews.kt`, Ringe und Antippen in `PistePlanScreen` (`MountainScreen.kt`)

## Plattform-Unterschiede
Keine im Verhalten. Bäume und Gebäude sind auf beiden Plattformen nicht berücksichtigt.
Android: Der Zeitregler liegt auf der Heute-Karte über der Tafel, die Ein/Aus-Einstellung steht in den
Quell-Einstellungen (`mapSun`, `sunWeather`). Der Test mit echtem Gelände (`ischglHasPlausibleSun`) läuft nur auf iOS, weil die JVM
keine WebP-Kacheln lesen kann; Android prüft dafür, dass das grobe Gelände über das Paket hinausreicht.

## Tests
`SkitrackerTests/Map/SunTests.swift` / Android `core/.../sun/SunTest.kt` (Sonnenstand, Schattenwurf einer Wand,
echtes Gelände nur iOS, Plan-Nummern, Zeitregler, Texte, Wolken und Nebel),
UI-Tests `testSunOnMapAndPlan` und `testSunTimeSlider` (`-sunTime` hält die Uhr an).
