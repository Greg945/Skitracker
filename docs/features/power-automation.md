# Akku-Profile und Automatik

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Spart Akku durch angepasste GPS-Raten und startet/stoppt optional automatisch.

## Verhalten
- Zustände Bewegung / Lift / Stillstand live aus Tempo, Barometer-Steigrate und Aktivität.
- Profile: Akku-Sparer, Ausgewogen (Ziel < 25 % am Tag), Präzise, Benutzerdefiniert; je Profil eine GPS-Konfiguration.
- Raus aus dem Lift nach 8 s ohne Steigen, Auto-Pause nach 2 min Stillstand, Aufwachen per Tempo,
  Höhenänderung ≥ 4 m oder Aktivität.
- Auto-Start (Standard aus): Gebiet um das Skigebiet überwachen, dann Mitteilung oder direkter Start.
- Auto-Stopp: 20 min außerhalb des Gebiets oder ab 15 Uhr 45 min Ruhe.
- Akkuverbrauch je Profil wird gemessen und in den Einstellungen gezeigt.

## Referenz-Code
- iOS: `Core/Power/PowerPolicy.swift`, `AutomationRules.swift`, `Services/AutoStartService.swift`, `BatteryMeter.swift`,
  `Features/Settings/PowerSettingsSections.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/power/PowerPolicy.kt`, `app/.../features/settings/SettingsScreen.kt`, `AutoStart` in `app/.../services/Notifications.kt`

## Plattform-Unterschiede
- Auto-Start: Android erlaubt nicht, aus dem Hintergrund einen Standort-Vordergrunddienst zu starten. Beim Betreten
  des Gebiets kommt deshalb immer die Mitteilung „Skitag starten?“, auch wenn „Direkt starten“ gewählt ist.
  Gebietsüberwachung mit `LocationManager.addProximityAlert` (ohne Play-Dienste), braucht Standort „Immer zulassen“.
- Akkuverbrauch wird über den Akkustand des Systems gemessen; beim Laden wird nicht gemessen (wie iOS).
