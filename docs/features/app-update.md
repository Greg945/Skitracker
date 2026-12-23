# App aktualisieren

**Stand:** iOS ✅ seit 4.0 · Android ✅ seit 0.9 (Build 28), noch keine Android-Version veröffentlicht

## Was es tut
Sucht auf GitHub nach einer neueren Version und führt zur Installation.

## Verhalten
- Einstellungen, ganz oben: „Nach Update suchen“. Seit iOS 4.2 (Build 37) sieht die App beim Öffnen der
  Einstellungen frisch nach (höchstens einmal pro Minute), sonst beim Öffnen der App höchstens stündlich (vorher täglich),
  nie während einer Aufzeichnung. Der Knopf bietet damit immer die neueste Version an. Android seit 4.2 (Build 37) genauso. Ein Mint-Punkt am Zahnrad zeigt, dass es etwas Neues gibt (seit iOS 4.1).
- Gibt es eine neuere: Versionsnummer, was neu ist, Größe und die Knöpfe.
  - **SideStore auf dem iPhone:** „Installieren“ öffnet SideStore mit der Datei. Ohne Computer.
  - **Sonst:** „Neue Version laden“ öffnet den Download für Sideloadly am PC.
- Eine iPhone-App kann sich nicht selbst installieren; das lässt iOS nicht zu.
- Verglichen wird nur die Build-Nummer. Es zählen nur Dateien aus dem eigenen Repo auf github.com.
- Es geht nichts über den Nutzer hinaus. Kein Zugangsschlüssel in der App, das Repo ist öffentlich.

## Neue Version veröffentlichen
**Immer, sofort nach dem Push eines neuen iOS-Builds** (Gregs Wunsch vom 23.12.2026: „der Update-Knopf soll immer das neueste
aktualisieren“): `ios/Tools/publish_release.py`. Das Skript baut das IPA aus dem hochgeladenen Stand von `main` in einer
sauberen Kopie, prüft Version und Bundle-ID, lädt es hoch und kontrolliert danach, was die App sieht. Neuerungen kommen aus
`AppVersion.changes` (Zeilen der aktuellen Versionsnummer). Anmeldung: der auf dem Mac gespeicherte Git-Zugang, er wird nie
ausgegeben oder gespeichert. Von Hand gilt:

Etikett `ios-<build>` (z. B. `ios-30`), Titel mit Versionsnummer („Skitracker 4.0 (Build 30)“), Beschreibung mit einer
Zeile je Neuerung („- …“), Datei `Skitracker.ipa` aus `ios/Tools/build_ipa.sh`. Entwürfe und Vorabversionen zählen nicht.

## Referenz-Code
- iOS: `Core/Update/AppRelease.swift`, `Services/UpdateService.swift`, `UpdateSection` in `Features/Settings/`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/update/AppRelease.kt`, `app/.../infrastructure/UpdateService.kt`, Gruppe „App“ in `app/.../features/settings/SettingsScreen.kt`

## Plattform-Unterschiede
Android: eigenes Etikett `android-<build>`, Datei `Skitracker.apk`. „Neue Version laden“ lädt das APK im Browser, antippen
installiert es. Das klappt nur mit demselben Signaturschlüssel wie die installierte App; deshalb wird erst veröffentlicht,
wenn feststeht, wo die Alltags-APK gebaut wird (`android/CLAUDE.md`).

## Tests
`StatusTests`/`NightFeatureTests`: neueste Version, fremde Etiketten, Entwürfe, fremde Adressen.
