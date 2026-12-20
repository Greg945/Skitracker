# Akku-Profile und Automatik

**Stand:** iOS ✅ seit 1.0, Genauigkeitsprofile neu seit 2.1, Automatisch sparen seit 2.5 · Android 🟡 (Stand iOS 2.0: alte Profile, ohne Sensorplan)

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
- **„Maximal für heute“**: Schalter auf Heute und in den Einstellungen, gilt bis Mitternacht, danach wieder das
  gewählte Profil.
- **Automatisch sparen** (Standard aus): unter einer Akku-Grenze (%) und/oder im Stromsparmodus auf ein
  Sparprofil wechseln (Standard Akku-Sparer, „Maximal für heute“ endet dann). Prüfung höchstens 1× pro Minute;
  Banner auf Heute nennt den Grund. Lädt der Akku wieder über die Grenze, bleibt das Sparen bis zum Ende der Aufzeichnung.
- Raus aus dem Lift nach 8 s ohne Steigen, Auto-Pause nach 2 min Stillstand, Aufwachen per Tempo,
  Höhenänderung ≥ 4 m oder Aktivität.
- Bewegungssensoren, die im Lift ruhen (z. B. „Technik“), starten schon, sobald es im Lift 3 s lang nicht mehr
  steigt (Bergstation), nicht erst beim Wechsel auf Fahrt nach 8 s (seit 2.7). GPS bleibt bis dahin gedrosselt.
- Auto-Start (Standard aus): Gebiet um das Skigebiet überwachen, dann Mitteilung oder direkter Start.
- Auto-Stopp: 20 min außerhalb des Gebiets oder ab 15 Uhr 45 min Ruhe.
- Akkuverbrauch wird je Profil gemessen, beim Benutzerdefinierten Plan je Plan-Einstellung; dazu die mittlere
  Rechenzeit der Fusion. Anzeige in den Einstellungen.

## Referenz-Code
- iOS: `Core/Power/SensorPlan.swift`, `Core/Power/PowerPolicy.swift`, `AutomationRules.swift`, `Services/AutoStartService.swift`, `BatteryMeter.swift`,
  `Features/Settings/PowerSettingsSections.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/power/PowerPolicy.kt`, `app/.../features/settings/SettingsScreen.kt`, `AutoStart` in `app/.../services/Notifications.kt`

## Plattform-Unterschiede
- Android-Stand ist noch iOS 2.0: Profile Akku-Sparer/Ausgewogen/Präzise/Benutzerdefiniert ohne Sensorplan,
  ohne „Maximal für heute“ und „Automatisch sparen“. Rohdaten mit 50/100 Hz brauchen dort `HIGH_SAMPLING_RATE_SENSORS`.
- Auto-Start: Android erlaubt nicht, aus dem Hintergrund einen Standort-Vordergrunddienst zu starten. Beim Betreten
  des Gebiets kommt deshalb immer die Mitteilung „Skitag starten?“, auch wenn „Direkt starten“ gewählt ist.
  Gebietsüberwachung mit `LocationManager.addProximityAlert` (ohne Play-Dienste), braucht Standort „Immer zulassen“.
- Akkuverbrauch wird über den Akkustand des Systems gemessen; beim Laden wird nicht gemessen (wie iOS).

## Tests
iOS: `ios/SkitrackerTests/Power/SensorPlanTests.swift`, `AutoSaveTests.swift`, UI-Test `testPowerSettingsAndLiveState`.
