# App aktualisieren

**Stand:** iOS ✅ seit 4.0 · Android ✅ seit 0.9 (Build 28), veröffentlicht seit 4.94 (Build 143.6)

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
- Verglichen wird nur die Build-Nummer, auf Android seit 143.6 mit Patch (143.6 ist neuer als 143.5). Es zählen nur Dateien aus dem eigenen Repo auf github.com.
- Es geht nichts über den Nutzer hinaus. Kein Zugangsschlüssel in der App, das Repo ist öffentlich.

## Fertige Dateien aus GitHub Actions
Jeder Push auf `main`, der eine App ändert, baut sie auf GitHub: [Android APK](https://github.com/Greg945/Skitracker/actions/workflows/android.yml),
[iPhone IPA](https://github.com/Greg945/Skitracker/actions/workflows/ios.yml). Von Hand: „Run workflow“. Die Datei
(`Skitracker-4.94-143.6.apk`, `Skitracker-4.97-146.ipa`) steht unten auf der Seite des Laufs unter „Artifacts“, 3 Tage lang,
Laden nur mit GitHub-Anmeldung. Der Update-Knopf der Apps sieht nur die Releases (nächster Abschnitt).

Die APK trägt den Schlüssel der installierten App (Secret `ANDROID_DEBUG_KEYSTORE_BASE64`, Debug-Schlüssel vom Windows-Laptop).
Der Lauf bricht ab, wenn der Fingerabdruck nicht mit `243ac472` beginnt. Fehlt das Secret, heißt die Datei `…-anderer-schluessel.apk`
lässt sich nicht als Update installieren und wird nicht veröffentlicht.

## Neue Version veröffentlichen
**Geht von selbst** (Gregs Wunsch vom 29.12.2026): Nach dem Bau auf GitHub veröffentlicht `scripts/ci_release.py` jede Build-Nummer, die es
noch nicht als Release gibt. Dafür reicht es, die Versionsnummer zu erhöhen und auf `main` zu pushen. **Die Releases sind öffentlich.**
Neuerungen sind die Zeilen aus `AppVersion.changes`, die es im letzten Release noch nicht gab, ohne neue Zeile bricht der Lauf ab.
Gleiche oder ältere Nummer: nichts passiert.
Beide Apps zählen seit 5.04 (Build 153) gemeinsam, eine App kann also Nummern überspringen (`../../SYNC.md` → „Versionsnummern“). Passen die Nummern
nicht zusammen, bricht der Lauf ab. Nach dem Push am Lauf nachsehen, ob beides geklappt hat.

Fällt GitHub aus, geht es für iOS am Mac mit `ios/Tools/publish_release.py`. Von Hand gilt:

Etikett `ios-<build>` (z. B. `ios-30`), Titel mit Versionsnummer („Skitracker 4.0 (Build 30)“), Beschreibung mit einer
Zeile je Neuerung („- …“), Datei `Skitracker.ipa` aus `ios/Tools/build_ipa.sh`. Entwürfe und Vorabversionen zählen nicht.

## Referenz-Code
- iOS: `Core/Update/AppRelease.swift`, `Services/UpdateService.swift`, `UpdateSection` in `Features/Settings/`
- Android (`android/`, `...` = `src/main/kotlin/com/greg/skitracker`): `core/.../core/update/AppRelease.kt`, `app/.../infrastructure/UpdateService.kt`, Gruppe „App“ in `app/.../features/settings/SettingsScreen.kt`

## Plattform-Unterschiede
Android: eigenes Etikett `android-<build>.<patch>`, immer mit Patch (`android-143.6`; seit Build 153 immer `.0`, z. B. `android-153.0`), Datei `Skitracker.apk`.
„Neue Version laden“ lädt das APK im Browser, antippen installiert es. Versionen bis 143.5 verglichen den Patch nicht. Sie überspringen
Etiketten mit Punkt; mit `android-14306` würden sie dauernd ein Update anzeigen. Von dort einmal von Hand aktualisieren.

**Android von Hand veröffentlichen** (nur wenn der Lauf nicht geht): die APK aus GitHub Actions oder vom
Windows-Laptop nehmen. Nur dort liegt der Schlüssel der installierten App (SHA-256 beginnt mit `243ac472`), eine APK vom Mac ließe sich nicht
als Update installieren.
1. APK des Laufs zum Commit laden oder am Laptop `main` holen, `:core:test` und `:app:assembleRelease`. Das APK mit `apksigner verify --print-certs` prüfen, am Redmi als Update installieren.
2. Als `Skitracker.apk` hochladen: `gh release create android-<build>.<patch> Skitracker.apk --draft --latest=false --target <commit>
   --title "Skitracker 4.94 für Android (Build 143.6)" --notes-file …`, eine Zeile je Neuerung („- …“).
3. Größe und SHA-256 am Entwurf vergleichen, dann `gh release edit <etikett> --draft=false --latest=false`.

## Tests
`StatusTests`/`NightFeatureTests`: neueste Version, fremde Etiketten, Entwürfe, fremde Adressen. Android: `AppReleaseTest`, dazu Patch und Etikett.
