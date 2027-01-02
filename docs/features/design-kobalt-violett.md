# Design „Kobalt & Violett“ (ersetzt „Pulverschnee“)

**Stand:** iOS ✅ seit 3.0, Farben „Plakat 1936“ ✅ seit 4.86, kräftiger eingesetzt ✅ seit 4.87, leichte Verläufe ✅ seit 4.88 · Android ✅ seit 0.4 (Build 14), Farben „Plakat 1936“ samt Verläufen seit 4.88: Farben, Sticker, Doodles, Landschaft, vier Tabs mit Unter-Tabs, Heute-Tafel und Tagesdetail

## Was es tut
Mutiges, verspieltes Erscheinungsbild im Stil eines Skizzenbuchs am Berg: zwei Hauptfarben, eine Kontrastfarbe,
Papier und Tinte. Große Zahlen, Sticker, viele kleine Grafiken und handgezeichnete Doodles. Vier Tabs mit Unter-Tabs.
Gregs Vorgaben:
- Bold-Sticker-Stil wie im zuerst geplanten „Tangerine“, aber nur in Blau und Lila.
- Zwei eher normale Hauptfarben und eine Kontrastfarbe.
- Abwechslungsreich, mit vielen Skizzen.

Verworfen wurden ein dunkelblaues Glas-Design und die Farben Tangerine/Orange mit Gelb.

## Farben
Seit iOS 4.86 (Gregs Wunsch vom 26.12.2026) gelten die Farben des Entwurfs „Plakat 1936“, eines Skiplakats der 1930er. Formen, Schrift und
Aufbau bleiben. Das ganze Plakat-Design liegt im Branch `design/plakat-1936`. Android hat dieselben Werte seit 4.88, dort heißen sie genauso (`AppColors`, `AppColors.gradient`, `AppColors.sky`).

| Rolle (Name im Code) | seit 4.86 | Wofür | davor |
|---|---|---|---|
| Auswahl (`cobalt`) | Gletscherblau `#3F6F9E` | Auswahl, gewählter Unter-Tab, Fortschritt, weiße Schrift darauf | Kobalt `#3A5BF0` |
| Kräftig (`violet`) | Plakatrot `#D42A34` | Hauptknopf, Start-Schieber, Abfahrten, kräftige Tafeln, weiße Schrift darauf | Violett `#7B4DFF` (Hauptknopf Kobalt) |
| Marker (`marker`) | Eisblau `#A9CBE0` | Markierungen, Bestwerte, Sticker; nur als Füllung mit Tinte darauf | Mint `#3EE0A8` |
| Marker als Schrift | Tannengrün `#1C5247` | | `#0E7A57` |
| Tinte (`ink`) | Nachtblau `#14284F` | Text, Ränder, Lifte, dunkle Flächen | `#14182E` |
| Seite | `#E4F0F8` (bis 4.86 `#F3F8FB`), Tafeln weiß | | `#F7F6FF` |
| Eishimmel (`band`) | `#93C1DF` | Kopf der Haupt-Tabs, oberer Rand jeder Seite; Schrift darauf nur Tinte | – |
| Helle Stufen | `cobaltSoft` `#C2DDEE`, `violetSoft` `#F7C9C6`, `markerSoft` `#BAD8EA`, Feld `#D8E8F3` | Kacheln, Heute-Tafel, Umschalter | |
| Anstehen | Gletscherblau hell `#5F8FB8` | | Beere `#B8408F` |
| Warnung | Dunkelrot `#A51A28` | | dunkle Beere `#9A2F7A` |

- Die eigene Spur auf der Karte ist rot mit nachtblauem Rand, damit sie sich von roten Pisten abhebt (davor violett mit weißem Rand).
- Fahrten ohne erkannte Piste sind in Diagrammen gletscherblau, nicht rot.
- Besonnte Pisten sind auf Karte und Plan eisblau (`sunMark` `#7FB8DE`), die Sonne in Wetter und Landschaft ist rot.
- Wählbare Farben des eigenen Avatars passen dazu; eine früher gewählte Farbe bleibt.
- Weiter unten genannte Farbnamen (Kobalt, Violett, Mint) meinen die Rollen aus dieser Tabelle.
- Farbe auf der Fläche (seit iOS 4.87, Gregs Wunsch vom 26.12.2026: „noch präsenter“):
  - Berg, Verlauf und Profil haben einen eisblauen Kopf mit Tinte-Linie darunter.
  - Höchstens eine oder zwei kräftige Tafeln je Seite: Winter-Tafel im Verlauf rot, offene Lifte und Pisten, eigenes Profil und die drei
    Tageswerte der Aufnahme gletscherblau. Darauf nur weiße Schrift, Kacheln darin weiß.
  - Kacheln (`StatTile`) sind eisblau, Abfahrten und „Bergab“ hellrot. Die Heute-Tafel ist eisblau, ihre Innenflächen weiß.
  - Symbole in Zeilen stehen weiß auf voller Farbe (`IconBadge`, mindestens 3 : 1).
- Leichte Verläufe „Gletscherlicht“ (seit iOS 4.88, Gregs Wahl vom 26.12.2026 aus vier Entwürfen): Jede Flächenfarbe läuft von links oben nach
  rechts unten, Köpfe und Seiten von oben nach unten. Die Farben der Tabelle oben gelten weiter für Schrift, Linien und Diagramme.

  | Fläche | von | bis |
  |---|---|---|
  | Auswahl (`cobalt`) | `#2F5C93` | `#3B7AA1` |
  | Kräftig (`violet`) | `#BE1F30` | `#D93A44` |
  | Tinte (`ink`) | `#14284F` | `#23406F` |
  | Marker (`marker`) | `#C6E3EE` | `#9CC3DE` |
  | Grün, Warnung (Symbole) | `#1F6B4B`, `#A51A28` | `#2A7D5E`, `#B92B38` |
  | `cobaltSoft` | `#DDF1F4` | `#BCD8EE` |
  | `violetSoft` | `#FBDDE0` | `#F6C6C0` |
  | `markerSoft` | `#D3EBF1` | `#BAD8EA` |
  | Feld | `#E6F3F7` | `#D2E4F2` |
  | Tafel weiß | `#FFFFFF` | `#EEF8FA` |
  | Seite | `#F0F9FA` | `#DAE8F5` |
  | Eishimmel (`band`) | `#6FA6D2` | `#C3E5EC` |

  - Schrift hat auf beiden Enden mindestens 4,5 : 1. Ränder und Schatten bleiben einfarbig.
  - Einfarbig bleiben Pistenfarben, Avatare, Balken in Diagrammen und die weißen Zeilen der Listen.
- Aufteilung nach der 60-30-10-Regel:
  - Blasses Eis und Weiß tragen die Fläche.
  - Gletscherblau und Rot tragen die Farbe.
  - Eisblau nur für kleine Akzente.
- Kein Orange und kein Gelb im App-Design (Gregs Wunsch). Pistenfarben bleiben trotzdem echt: blau, rot, schwarz
  (mit hellem Rand), Skiroute orange.

## Verhalten
- Schrift:
  - SF Pro breit: Black für große Titel und Zahlen, Bold für Kennzahlen und Zwischentitel.
  - Zahl groß, Einheit klein daneben (`BigNumber`).
  - Kleine Etiketten in normaler Schreibung, halbfett, ohne Versalien und Sperrung.
- Sticker-Stil:
  - Schrift hat mindestens 4,5 : 1 Kontrast auf Weiß, Papier, Feldern (seit 4.52) und den hellen Stufen (seit 4.87, Grün ausgenommen: nur auf Weiß, Papier und Feldern): Nebensächliches `#4A5A78` (Android `#666B83`), Grün als Schrift
    `#1F6B4B` (Android `#267A4B`). Das frühere helle Grau `#9398AD` (`Theme.quiet`, 2,9 : 1) ist nur noch für Hilfslinien und ruhige Flächen da.
  - Schrift auf einer Farbe kommt aus `Theme.onFill`: Weiß auf Kobalt, Violett, Tinte und den Pisten, Tinte auf Mint und auf dem Orange der
    Skirouten; auf Violett und Kobalt nie durchscheinend (seit 4.55).
  - Auf der kleinen Heute-Tafel steht nur der dringendste Hinweis: Sturz eines Freundes, Standort fehlt, Sichern geht nicht, letzter Lift in
    höchstens 30 min, Akku reicht nicht (seit 4.58).
  - Auf der Heute-Tafel stehen höchstens zwei Hinweise, die wichtigsten zuerst (Sturz eines Freundes, Standort, Speicher, Heimweg, Akku, dann
    Auskünfte); „x weitere Hinweise“ klappt den Rest auf. Hochgezogen stehen alle da (seit 4.52).
  - Tafeln mit 1,5 pt Tinte-Rand und hartem Versatz-Schatten (3 pt, ohne Unschärfe).
  - Knöpfe drücken sich beim Antippen in ihren Schatten.
  - Kein Blur (Akku).
- Abwechslung:
  - Tafeln wechseln zwischen Weiß, Kobalt-hell, Violett-hell und Mint-hell (`Theme.fills`).
  - Einzelne kräftige Tafeln in Kobalt oder Violett mit weißer Schrift.
  - Große Flächen nur in den hellen Stufen; volles Mint nur für kleine Dinge (Chips, Knöpfe, Auswahl).
- Skizzen:
  - Doodles (`Doodle`):
    - Motive: Schneeflocke, Gondel, Gipfel mit Fahne, Sonne, Stern, gekreuzte Ski, Skibrille, Schneemann, Schlangenlinie.
    - Gezeichnet mit Tinte-Strichen, leicht schief, mit farbigem Klecks dahinter.
  - Leere Zustände zeigen ein Doodle mit kurzer Erklärung.
  - `SketchSkier`, `SketchCircle` und `SketchNote` dienen als Anmerkungen („dein bester Tag!“).
  - Überschriften stehen allein: kein Strich darunter, kein Doodle daneben (Gregs Wunsch vom 30.12.2026, iOS 5.01, Android 4.94 Build 143.15).
- Landschaft (`AlpineScene`): violetter Himmel, Kobalt-Berge mit Tinte-Umriss, Mint-Sonne.
- Rückmeldung:
  - Antippen federt (0,96) und vibriert leicht.
  - Unter-Tabs gleiten mit einer Feder, Zahlen zählen hoch.
  - Diagramme sind antippbar.
- Einheitliche Regeln (seit iOS 4.0):
  - Auswahl ist immer Kobalt, Mint heißt Bestwert.
  - Nur was man antippen kann, hat einen Schatten.
  - Kacheln einer Reihe sind gleich groß. Leere Bereiche fehlen ganz.
  - Knöpfe mindestens 52 pt hoch (Handschuhe).
  - Android: Anstehen ist Beere `#B8408F`, Warnungen dunkle Beere `#9A2F7A`, Rot nur für rote Pisten und Notfälle. iOS seit 4.86 siehe Tabelle.
  - „Bewegung reduzieren“ schaltet Federn und Schieben ab.
- Gliederung iOS ab 4.0 (Android noch wie 3.5, siehe `history.md`):
  - **Heute**: Karte oder Pistenplan. Vor dem Start nur Wetter, Freunde und Start; bei der Aufnahme Tempo groß und drei
    Werte, der Rest beim Hochziehen.
  - **Berg**: Übersicht · Pisten & Lifte · Navi.
  - **Untertitel** (seit 5.10, Gregs Wunsch vom 2.1.2027): Eine Zeile unter dem Titel eines Knopfs nur für einen Zustand oder Wert („Aus“, „Sensor am Bein“), nie als
    Erklärung, was der Knopf macht. Was nichts mit dem Skigebiet zu tun hat, liegt auf „Heute“ hinter dem Knopf „Tools“.
  - **Verlauf**: Tage · Bestwerte.
  - **Profil**: Ich · Freunde.
- Alle Werte in den Theme-Dateien, keine festen Farben/Größen in Bildschirmen.
- Zurück heißt zurück (iOS schon immer durch das System, Android seit 4.94 Build 143.19, Gregs Wunsch vom 31.12.2026): Nach dem Schließen einer
  Unterseite und nach einem Wechsel zwischen den vier Tabs steht jede Seite noch an derselben Stelle, mit denselben Filtern und aufgeklappten
  Karten. Neu geöffnete Seiten und die nächste Übung im Kurs beginnen oben. Ausnahme auf Android: „Heute“ schließt beim Tabwechsel das Blatt über der Karte.

## Referenz-Code
- iOS:
  - `DesignSystem/Theme.swift`, `Components.swift`, `Bold.swift`
  - `Doodles.swift` (Doodle, DoodleEmptyState)
  - `DayCharts.swift`, `StatGrid.swift`
  - `App/AppTab.swift` (Tabs, `AppRouter`, Doodle je Unterseite)
- Android: `android/app/src/main/kotlin/com/greg/skitracker/designsystem/` (`Theme.kt`, `Components.kt`, `Bold.kt`,
  `Doodles.kt`, `AlpineScene.kt`, `DayRelief.kt`), `app/AppTab.kt` (Tabs, `AppRouter`)

## Plattform-Unterschiede
- iOS nutzt die System-Tableiste (iOS 26: schwebende Glas-Pille, in Kobalt eingefärbt).
- Android:
  - Material-3-Navigationsleiste mit vier Zielen, gleiche Farben und Formen.
  - Doodles als Compose-`Canvas`.
  - Schrift: Systemschrift (Roboto) in ExtraBold/Black statt SF Pro breit.
  - Das Tagesdetail-Blatt ist ein eigenes ziehbares Panel (kein System-Sheet), damit die Karte bedienbar bleibt.
