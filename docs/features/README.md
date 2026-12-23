# Funktionen und Stand je Plattform

Jede Funktion hat eine eigene Datei, die beschreibt, **was** sie tut (für beide Plattformen gleich).
Wie sie umgesetzt ist, steht im Code der jeweiligen Plattform; der Abschnitt „Referenz-Code“ zeigt wohin.
Neue Funktion → Datei nach [`_TEMPLATE.md`](_TEMPLATE.md) anlegen und hier eintragen (siehe `../../CLAUDE.md`).

Zeichen: ✅ fertig · 🟡 teilweise · ⏳ fehlt noch · ➖ auf dieser Plattform nicht nötig

| Funktion | iOS | Android |
|---|---|---|
| [Skitag aufzeichnen](tracking.md) | ✅ | ✅ |
| [Abfahrten und Liftfahrten erkennen](segments.md) | ✅ | ✅ |
| [Skigebiets-Daten (Ischgl)](resort-data.md) | ✅ | ✅ |
| [Pisten und Lifte zuordnen](map-matching.md) | ✅ | ✅ |
| [Karte und Pistenplan](map.md) | ✅ | ✅ |
| [Pisten- und Lift-Detail](element-detail.md) | ✅ | ✅ |
| [Pisten-Videos](piste-videos.md) | ✅ | ✅ |
| [Sonne auf den Pisten](sun.md) | ✅ | ✅ |
| [Abfahrts-Analyse, Rekorde, Pisten-Fortschritt](run-analysis.md) | ✅ | ✅ |
| [Technik-Analyse](technique.md) | ✅ | ✅ |
| [Sensorfusion und Schwung-Analyse](sensor-fusion.md) | ✅ | ✅ |
| [Höhe und Barometer-Prüfung](altitude.md) | ✅ | ✅ |
| [Akku-Profile und Automatik](power-automation.md) | ✅ | ✅ |
| [Skitage, Tagesdetail, Verlauf und Profil](history.md) | ✅ | ✅ |
| [Backup](backup.md) | ✅ | ✅ |
| [Teilen-Bild](share-image.md) | ✅ | ✅ |
| [Tag abspielen](day-replay.md) | ✅ | ✅ |
| [Sprach- und Kurzbefehle](voice-shortcuts.md) | ✅ | ✅ |
| [Signatur-Ablauf](signature-expiry.md) | ✅ | ➖ |
| [Wartezeiten](wait-times.md) | ✅ | ✅ |
| [Sturz-Hinweis](fall-detection.md) | ✅ | ✅ |
| [Wetter](weather.md) | ✅ | ✅ |
| [Entwickler-Werkzeuge](developer-tools.md) | ✅ | 🟡 |
| [Design „Kobalt & Violett“](design-kobalt-violett.md) | ✅ | ✅ |
| [Navigation auf der Piste](navigation.md) | ✅ | ✅ |
| [Crew-Karten, Rangliste und Beispielfreund](crew.md) | ✅ | ✅ |
| [Live-Crew: Freunde live auf der Karte](live-crew.md) | ✅ | ✅ |
| [Tempo am Sperrbildschirm](lock-screen.md) | ✅ | ✅ |
| [Offene Lifte und Pisten, Lawinenstufe](resort-status.md) | ✅ | ✅ |
| [Letzter Heimweg](way-home.md) | ✅ | ✅ |
| [Skitag korrigieren](day-edit.md) | ✅ | ✅ |
| [App aktualisieren](app-update.md) | ✅ | ✅ |

iOS 4.0 (23.12.2026) hat außerdem den Aufbau gestrafft und bekannte Funktionen erweitert (Stundenwetter, automatisches Backup,
Ansagen, Treffpunkt, Winter-Auswahl). Auf Android fehlt das noch; es steht je Datei unter „seit iOS 4.0“.

Android-Stand 0.4 (Build 11, 22.12.2026): auf iOS-Stand 3.1 gebracht (Sensorfusion, Höhe, Akku-Pläne, Navi, Crew,
neues Design). Offen: Tagesdetail und Heute-Tafel im neuen Design, einige Entwickler-Werkzeuge, ein echter Tag am Berg.
Was fehlt oder anders ist, steht in der jeweiligen Datei unter „Plattform-Unterschiede“ und in [`../../SYNC.md`](../../SYNC.md).

Gemeinsame Dateiformate: [`../formats.md`](../formats.md).
