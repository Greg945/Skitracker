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
- Android: –

## Plattform-Unterschiede
Android: Gebietsüberwachung per Geofencing (Play-Dienste, Rückfrage) oder eigener Standort-Check; Hintergrundstart
eines Vordergrunddienstes ist eingeschränkt → eher Mitteilung statt Direktstart.
