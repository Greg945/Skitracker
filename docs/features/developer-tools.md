# Entwickler-Werkzeuge (Sensoren live, Sensor-Labor, Replay-Diagnose)

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Hilft beim Prüfen ohne echten Skitag.

## Verhalten
- Einstellungen → Entwickler → **Sensoren live**: Rohwerte aller Sensoren mit Rate, Alter, Zählern.
- **Sensor-Labor** (wie phyphox): 10 Sensoren mit Live-Kurven, CSV-Export, Experimente Hangneigung und Höhen-Vergleich.
- **Replay-Diagnose / Testmodus**: `.skireplay` in die echte Pipeline einspeisen, Tempo bis 300× oder sofort.
- Versionsanzeige mit Änderungen unten in den Einstellungen.

## Referenz-Code
- iOS: `Features/Debug/`, `Features/SensorLab/`, `Infrastructure/Replay/`, `Core/Sensors/SensorSnapshot.swift`
- Android: –

## Plattform-Unterschiede
Android: Sensorliste über `SensorManager`, verfügbare Sensoren je Gerät verschieden.
