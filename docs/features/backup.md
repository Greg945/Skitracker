# Backup exportieren und einlesen

**Stand:** iOS ✅ seit 1.0, automatisch seit 4.0 · Android: siehe `README.md`, automatisch ✅ seit 0.9 (Build 28)

## Was es tut
Sichert alle Skitage in eine Datei und liest sie wieder ein (Pflicht, weil Daten nur lokal liegen).

## Verhalten
- Einstellungen → „Skitage sichern“ (seit 4.83 eine eigene Seite) → Export: JSON-Datei über das Teilen-Menü / Dateien.
- Fotos der Skitage (`day-photos.md`) sind nicht dabei.
- Import: Datei wählen, vorhandene Tage (gleiche ID) werden nicht doppelt angelegt. Tage, deren Punkte sich nicht lesen lassen (beschädigt
  oder aus einer neueren App), werden mit Datum gemeldet und ausgelassen (seit iOS 4.40 und Android 4.40); vorher entstand ein leerer Tag, der
  den guten Stand später aussperrte.
- Format in `docs/formats.md`; Abschnitte werden nach dem Import neu berechnet. Seit iOS 4.47 neben dem Hauptthread: Die App bleibt bedienbar,
  in den Einstellungen steht so lange „Backup wird eingespielt …“ (Android seit 4.47 gleich).
- **Automatisch** (seit iOS 4.0, Standard an): nach jedem Skitag eine Datei nach „Auf meinem iPhone → Skitracker →
  Backups“. Die letzten 3 bleiben, dazu seit iOS 4.17 (Android 4.17) immer die größte: Nach einem Datenverlust würden sonst drei neue Skitage
  die letzte vollständige Sicherung verdrängen. Eigene Dateien dort werden nie angefasst.
- Diese Dateien verschwinden mit der App. Deshalb erinnern die Einstellungen nach 14 Tagen ohne eigenen Export an eine
  Kopie außerhalb des iPhones.
- **Plattformübergreifend:** Ein iPhone-Backup muss auf Android lesbar sein und umgekehrt.

## Referenz-Code
- iOS: `Infrastructure/Backup/BackupService.swift`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/backup/BackupFile.kt`, `core/.../core/store/DayStore.kt`, `app/.../features/settings/SettingsScreen.kt`

## Plattform-Unterschiede
Android: Export und Import über die System-Dateiauswahl (`CreateDocument`/`OpenDocument`). Gleiches JSON-Format,
ein Backup vom iPhone lässt sich auf Android einlesen und umgekehrt (Test `backupRoundTripBetweenStores`).
Android: Das automatische Backup liegt in „Downloads/Skitracker“ (MediaStore) und übersteht damit auch ein Löschen der
App (`app/.../infrastructure/AutoBackupService.kt`, Regeln in `core/.../core/backup/AutoBackup.kt`).
