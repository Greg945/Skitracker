# Akku-Profile und Automatik

**Stand:** iOS ✅ seit 1.0, Genauigkeitsprofile neu seit 2.1, Automatisch sparen seit 2.5 · Android ✅ seit 0.3 (Build 9)

## Was es tut
Spart Akku durch angepasste GPS-Raten und startet/stoppt optional automatisch.

## Verhalten
- Zustände Bewegung / Lift / Stillstand live aus Tempo, Barometer-Steigrate und Aktivität.
- Profile sind Vorlagen für einen **Sensorplan** (GPS je Abfahrt/Lift/Pause, Drosseln im Lift, Auto-Pause,
  Bewegungssensoren, Fusion, wie lange Rohdaten bleiben):
  - **Akku-Sparer**: GPS grob (Lift 100 m/80 m, Pause 100 m/200 m), keine Bewegungssensoren, keine Fusion.
  - **Ausgewogen** (Standard, Ziel < 25 % am Tag): Bewegungssensoren 25 Hz nur für die Live-Technik (1-Hz-Werte).
  - **Technik**: GPS „beste“ ohne Distanzfilter in der Abfahrt, Bewegungs-Rohdaten 50 Hz, Fusion nach jeder Abfahrt.
  - **Maximal** (Rohwert `precise`): Navigations-GPS auch im Lift, 100 Hz auch im Lift, Fusion nach jeder Abfahrt,
    Rohdaten behalten.
  - **Benutzerdefiniert**: jeder Wert einzeln (Feinsteuerung Genauigkeit ↔ Akku); Start ist „Ausgewogen“.
  - Rohdaten (`.skimotion`) werden nach 14 Tagen gelöscht (außer Maximal); Speicherplatz steht in den Einstellungen.
- Die Einstellungen zeigen Akku-Sparer, Ausgewogen, Technik und (wieder seit iOS 4.5) Maximal; Benutzerdefiniert und alle
  Einzelwerte liegen unter „Erweitert“.
- **Mindestabstand rechnet die App** (seit iOS 4.51, `DistanceGate`, nur iOS): In Lift und Pause zählt ein Punkt erst nach 50 bis 200 m. Früher stand das
  in `CLLocationManager.distanceFilter`. Seit iOS 16.4 kann iOS eine App aber im Hintergrund anhalten, die gleichzeitig größere Ortswechsel
  überwacht (Neustart nach Abbruch, `tracking.md`) und grobe Genauigkeit mit Mindestabstand verlangt
  ([Apple](https://developer.apple.com/forums/thread/726945)). Was der Rest der App sieht, bleibt gleich.
- **Kein Mindestabstand in Fahrt** (seit iOS 4.7, alle Vorlagen): Er spart am GPS-Empfänger nichts, aber im Stand fehlten die Punkte für
  Tacho, Auto-Pause und Sturz-Hinweis. In Lift und Pause bleibt das GPS gedrosselt.
- **„Maximal für heute“**: Schalter in den Einstellungen (bis iOS 3.5 auch auf Heute), gilt bis Mitternacht, danach wieder das
  gewählte Profil.
- **Automatisch sparen** (Standard aus): unter einer Akku-Grenze (%) und/oder im Stromsparmodus auf ein
  Sparprofil wechseln (Standard Akku-Sparer, „Maximal für heute“ endet dann). Prüfung höchstens 1× pro Minute;
  Banner auf Heute nennt den Grund. Lädt der Akku wieder über die Grenze, bleibt das Sparen bis zum Ende der Aufzeichnung.
- Raus aus dem Lift nach 8 s ohne Steigen, Auto-Pause nach 2 min Stillstand, Aufwachen per Tempo,
  Höhenänderung ≥ 4 m oder Aktivität. Seit iOS 4.28 und Android 4.28 weckt auch der Ort: mehr als 50 m und mehr als die gemeldete
  Genauigkeit vom Beginn der Pause entfernt. Grobe Ortungen haben oft kein Tempo, ohne Barometer fehlt die Höhenänderung, dann bliebe
  nur die Geh-Erkennung. Absicherung: In den Replays weckte schon vorher immer etwas anderes, höchstens ein Aufwachen mehr am Tag. Mindestabstand in der Pause jetzt 50 statt 100 m (Ausgewogen, Technik).
- Bewegungssensoren, die im Lift ruhen (z. B. „Technik“), starten schon, sobald es im Lift 3 s lang nicht mehr
  steigt (Bergstation), nicht erst beim Wechsel auf Fahrt nach 8 s (seit 2.7). GPS bleibt bis dahin gedrosselt.
- Auto-Start (Standard aus): beim Betreten einer Zone Mitteilung oder direkter Start. Seit iOS 4.15 (`AutoStartRule`) sind das die fünf
  Talstationen in Ischgl und Samnaun (200 m) und die Drehkreuze am Berg (700 m; mindestens 5 Liftstationen in 500 m und 800 m über der
  tiefsten Talstation: Idalp und Alp Trida). Höchstens einmal am Tag, nur von 7 bis 15 Uhr und nicht, wenn es heute schon
  einen Skitag gibt. Geht der direkte Start nicht, fragt die App per Mitteilung. Android seit 4.15 ebenso, fragt dort aber immer per Mitteilung. Vorher ein Kreis von bis zu 10 km um das
  Gebiet: Wer dort übernachtet, verlässt ihn nie, dann kam nur bei der Anreise etwas.
- Auto-Stopp: 20 min außerhalb des Gebiets oder ab 15 Uhr 45 min Ruhe. Seit iOS 4.27 und Android 4.27 (`ValleyLevel`) gilt die
  Ruhe am Berg (mehr als 200 m über der nächsten Talstation im Ort) erst ab 19 Uhr: Vorher endete der Tag auf der Hütte, und die
  Abfahrten danach fehlten. Der Auto-Stopp meldet sich jetzt mit einer Mitteilung.
  Nach einem Neustart der App zählt die Ruhe neu (seit iOS 4.30 und Android 4.30): Vorher galt der Tagesbeginn als letzte Bewegung, und
  am Nachmittag konnte der Tag sofort enden.
  Ist er aus (Standard), kommt unter denselben Bedingungen einmal je Tag die Erinnerung „Dein Skitag läuft noch“.
  Wird auch sie übersehen, endet der Tag nach 4 h ohne Bewegung zwischen 18 und 6 Uhr von selbst (seit iOS 4.37 und Android 4.37), auch bei ausgeschaltetem
  Auto-Stopp, sonst liefe das GPS die ganze Nacht.
- **Akku reicht bis** (seit iOS 4.35 und Android 4.35, `BatteryOutlook`): auf der hochgezogenen Tafel, jede Minute neu, auf 10 min gerundet, bis 10 % Reserve.
  Verbrauch aus heute und früheren Messungen desselben Profils (diese zählen höchstens 2 h mit); ohne frühere erst nach 1 h und 3 %. Beim
  Laden nichts. Wäre der Akku vor 17 Uhr leer, steht nach einer halben Stunde ein Hinweis auf Heute. Laden unterwegs beendet jetzt den
  Messabschnitt, vorher senkte es den gemessenen Verbrauch.
- Akkuverbrauch wird je Profil gemessen, beim Benutzerdefinierten Plan je Plan-Einstellung; dazu die mittlere
  Rechenzeit der Fusion. Anzeige in den Einstellungen.

## Referenz-Code
- iOS: `Core/Power/SensorPlan.swift`, `Core/Power/PowerPolicy.swift`, `AutomationRules.swift`, `Services/AutoStartService.swift`, `BatteryMeter.swift`,
  `Features/Settings/PowerSettingsSections.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/power/PowerPolicy.kt`, `app/.../features/settings/SettingsScreen.kt`, `AutoStart` in `app/.../services/Notifications.kt`

## Plattform-Unterschiede
- Rohdaten mit 50/100 Hz brauchen auf Android `HIGH_SAMPLING_RATE_SENSORS`. Ob das Redmi Note 10 Pro die 50 Hz
  wirklich liefert, zeigt der Rohdaten-Speicher (Einstellungen → Akku → Speicher).
- Auto-Start: Android erlaubt nicht, aus dem Hintergrund einen Standort-Vordergrunddienst zu starten. Beim Betreten
  des Gebiets kommt deshalb immer die Mitteilung „Skitag starten?“, auch wenn „Direkt starten“ gewählt ist.
  Gebietsüberwachung mit `LocationManager.addProximityAlert` (ohne Play-Dienste), braucht Standort „Immer zulassen“.
- Akkuverbrauch wird über den Akkustand des Systems gemessen; beim Laden wird nicht gemessen (wie iOS).

## Tests
iOS: `ios/SkitrackerTests/Power/SensorPlanTests.swift`, `AutoSaveTests.swift`, UI-Test `testPowerSettingsAndLiveState`.
