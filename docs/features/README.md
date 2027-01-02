# Funktionen und Stand je Plattform

Jede Funktion hat eine eigene Datei, die beschreibt, **was** sie tut (für beide Plattformen gleich).
Wie sie umgesetzt ist, steht im Code der jeweiligen Plattform; der Abschnitt „Referenz-Code“ zeigt wohin.
Neue Funktion → Datei nach [`_TEMPLATE.md`](_TEMPLATE.md) anlegen und hier eintragen (siehe `../../CLAUDE.md`).

Zeichen: ✅ fertig · 🟡 teilweise · ⏳ fehlt noch · ➖ auf dieser Plattform nicht nötig

| Funktion | iOS | Android |
|---|---|---|
| [Skitag aufzeichnen](tracking.md) | ✅ | 🟡 |
| [Abfahrten und Liftfahrten erkennen](segments.md) | ✅ | ✅ |
| [Skigebiets-Daten (Ischgl)](resort-data.md) | ✅ | ✅ |
| [Pisten und Lifte zuordnen](map-matching.md) | ✅ | ✅ |
| [Karte und Pistenplan](map.md) | ✅ | ✅ |
| [Pisten- und Lift-Detail](element-detail.md) | ✅ | ✅ |
| [Pisten-Videos](piste-videos.md) | ✅ | ✅ |
| [Snowboard lernen](learn-snowboard.md) | ✅ | ✅ |
| [Restaurants mit Speisekarten](restaurants.md) | ✅ | ✅ |
| [Sonne auf den Pisten](sun.md) | ✅ | ✅ |
| [Abfahrts-Analyse, Rekorde, Pisten-Fortschritt](run-analysis.md) | ✅ | ✅ |
| [Technik-Analyse](technique.md) | ✅ | ✅ |
| [Sensorfusion und Schwung-Analyse](sensor-fusion.md) | ✅ | ✅ |
| [Höhe und Barometer-Prüfung](altitude.md) | ✅ | 🟡 |
| [Akku-Profile und Automatik](power-automation.md) | ✅ | ✅ |
| [Skitage, Tagesdetail, Verlauf und Profil](history.md) | ✅ | ✅ |
| [Backup](backup.md) | ✅ | ✅ |
| [Skitage aus anderer App (GPX)](gpx-import.md) | ✅ | ✅ |
| [Teilen-Bild](share-image.md) | ✅ | ✅ |
| [Skitag zu Strava](strava-export.md) | ✅ | ✅ |
| [Tag abspielen](day-replay.md) | ✅ | ✅ |
| [Sprach- und Kurzbefehle](voice-shortcuts.md) | ✅ | ✅ |
| [Signatur-Ablauf](signature-expiry.md) | ✅ | ➖ |
| [Wartezeiten](wait-times.md) | ✅ | ✅ |
| [Notfall](emergency.md) | ✅ | ✅ |
| [Startklar?](readiness.md) | ✅ | ✅ |
| [Sturz-Hinweis](fall-detection.md) | ✅ | ✅ |
| [Wetter](weather.md) | ✅ | ✅ |
| [Webcams](webcams.md) | ✅ | ✅ |
| [Fotos am Skitag](day-photos.md) | ✅ | ✅ |
| [Messqualität, Protokoll und Export](recording-log.md) | ✅ | ✅ |
| [Entwickler-Werkzeuge](developer-tools.md) | ✅ | ✅ |
| [KI-Technikanalyse mit Video](ai-technique.md), zum Testen | 🟡 | 🟡 |
| [Band-Test (Huawei Band)](band-test.md), nur zum Testen | ➖ | ✅ |
| [Huawei Band als Anzeige](band-display.md) | ➖ | ✅ |
| [Snowboard-Kurs auf dem Huawei Band](band-course.md) | ➖ | ✅ |
| [Einstellungen durchsuchen](settings-search.md) | ✅ | ✅ |
| [Design „Kobalt & Violett“](design-kobalt-violett.md), iOS seit 4.86 in den Farben „Plakat 1936“ (kräftiger seit 4.87, leichte Verläufe seit 4.88) | ✅ | ✅ |
| [Navigation auf der Piste](navigation.md) | ✅ | ✅ |
| [Freunde-Profile, Rangliste und Beispielfreund](crew.md) | ✅ | ✅ |
| [Freunde live auf der Karte](live-crew.md) | ✅ | ✅ |
| [Pisten bewerten](piste-ratings.md) | ✅ | ✅ |
| [Zeitvergleich mit Freunden auf derselben Piste](friend-times.md) | ✅ | ✅ |
| [Abfahrt im Lift ansagen](run-voice.md) | ✅ | ✅ |
| [Tempo am Sperrbildschirm](lock-screen.md) | ✅ | ✅ |
| [Offene Lifte und Pisten, Lawinenstufe](resort-status.md) | ✅ | ✅ |
| [Letzter Heimweg](way-home.md) | ✅ | ✅ |
| [Ferienwohnung und Busplan](bus.md) | ✅ | ✅ |
| [Skitag korrigieren](day-edit.md) | ✅ | ✅ |
| [App aktualisieren](app-update.md) | ✅ | ✅ |
| [App-Symbol](app-icon.md) | ✅ | ✅ |

Stand 5.12 (Build 161, 2.1.2027): Beide Apps haben alle Funktionen, bis auf das Huawei Band (nur Android), und dieselbe Versionsnummer
(`../../SYNC.md` → „Versionsnummern“). Offen auf Android (🟡): ein echter Tag am Berg.
Was fehlt oder anders ist, steht in der jeweiligen Datei unter „Plattform-Unterschiede“ und in [`../../SYNC.md`](../../SYNC.md).

Gemeinsame Dateiformate: [`../formats.md`](../formats.md).
