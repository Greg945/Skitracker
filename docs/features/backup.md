# Backup exportieren und einlesen

**Stand:** iOS ✅ seit 1.0 · Android ⏳

## Was es tut
Sichert alle Skitage in eine Datei und liest sie wieder ein (Pflicht, weil Daten nur lokal liegen).

## Verhalten
- Einstellungen → Export: JSON-Datei über das Teilen-Menü / Dateien.
- Import: Datei wählen, vorhandene Tage (gleiche ID) werden nicht doppelt angelegt.
- Format in `docs/formats.md`; Abschnitte werden nach dem Import neu berechnet.
- **Plattformübergreifend:** Ein iPhone-Backup muss auf Android lesbar sein und umgekehrt.

## Referenz-Code
- iOS: `Infrastructure/Backup/BackupService.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/backup/BackupFile.kt`, `core/.../core/store/DayStore.kt`, `app/.../features/settings/SettingsScreen.kt`

## Plattform-Unterschiede
Android: Export und Import über die System-Dateiauswahl (`CreateDocument`/`OpenDocument`). Gleiches JSON-Format,
ein Backup vom iPhone lässt sich auf Android einlesen und umgekehrt (Test `backupRoundTripBetweenStores`).
