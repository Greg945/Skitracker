# Design „Kobalt & Violett“ (ersetzt „Pulverschnee“)

**Stand:** iOS ✅ seit 3.0 · Android ✅ seit 0.4 (Build 14): Farben, Sticker, Doodles, Landschaft, vier Tabs mit Unter-Tabs, Heute-Tafel und Tagesdetail

## Was es tut
Mutiges, verspieltes Erscheinungsbild im Stil eines Skizzenbuchs am Berg: zwei Hauptfarben, eine Kontrastfarbe,
Papier und Tinte. Große Zahlen, Sticker, viele kleine Grafiken und handgezeichnete Doodles. Vier Tabs mit Unter-Tabs.
Gregs Vorgaben:
- Bold-Sticker-Stil wie im zuerst geplanten „Tangerine“, aber nur in Blau und Lila.
- Zwei eher normale Hauptfarben und eine Kontrastfarbe.
- Abwechslungsreich, mit vielen Skizzen.

Verworfen wurden ein dunkelblaues Glas-Design und die Farben Tangerine/Orange mit Gelb.

## Farben
- **Kobalt** `#3A5BF0`: Hauptknopf, Auswahl, gewählter Unter-Tab, Fortschritt. Weiße Schrift darauf.
- **Violett** `#7B4DFF`:
  - Abfahrten (auch der Track auf der Karte, hebt sich von blauen, roten und schwarzen Pisten ab).
  - Zweite Tafelfarbe, Himmel der Landschaft.
  - Helle Stufe: `#EAE1FF`.
- **Marker** `#3EE0A8` (Gletscher-Mint):
  - Kontrast für Markierungen, Bestwerte, Sticker und den Marker-Strich unter Titeln.
  - Nur als Füllung mit Tinte darauf; als Schrift die dunkle Stufe `#0E7A57`.
- Neutrale Farben:
  - Kühles, leicht lila getöntes Papier `#F7F6FF` für die Seite, Weiß für Tafeln.
  - Tinte in dunklem Navy `#14182E` für Text, Ränder, Lifte und dunkle Flächen.
- Aufteilung nach der 60-30-10-Regel:
  - Papier und Weiß tragen die Fläche.
  - Kobalt und Violett tragen die Farbe.
  - Mint nur für kleine Akzente.
- Kein Orange und kein Gelb im App-Design (Gregs Wunsch). Pistenfarben bleiben trotzdem echt: blau, rot, schwarz
  (mit hellem Rand), Skiroute orange.

## Verhalten
- Schrift:
  - SF Pro breit: Black für große Titel und Zahlen, Bold für Kennzahlen und Zwischentitel.
  - Zahl groß, Einheit klein daneben (`BigNumber`).
  - Kleine Etiketten in normaler Schreibung, halbfett, ohne Versalien und Sperrung.
- Sticker-Stil:
  - Schrift hat mindestens 4,5 : 1 Kontrast auf Weiß, Papier und Feldern (seit iOS 4.52, Android ⏳): Nebensächliches `#666B83`, Grün als Schrift
    `#267A4B`. Das frühere helle Grau `#9398AD` (`Theme.quiet`, 2,9 : 1) ist nur noch für Hilfslinien und ruhige Flächen da.
  - Schrift auf einer Farbe kommt aus `Theme.onFill`: Weiß auf Kobalt, Violett, Tinte und den Pisten, Tinte auf Mint und auf dem Orange der
    Skirouten; auf Violett und Kobalt nie durchscheinend (seit iOS 4.55, Android ⏳).
  - Auf der kleinen Heute-Tafel steht nur der dringendste Hinweis: Sturz eines Freundes, Standort fehlt, Sichern geht nicht, letzter Lift in
    höchstens 30 min, Akku reicht nicht (seit iOS 4.58, Android ⏳).
  - Auf der Heute-Tafel stehen höchstens zwei Hinweise, die wichtigsten zuerst (Sturz eines Freundes, Standort, Speicher, Heimweg, Akku, dann
    Auskünfte); „x weitere Hinweise“ klappt den Rest auf. Hochgezogen stehen alle da (seit iOS 4.52, Android ⏳).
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
  - Jede Unterseite hat ihr eigenes Doodle neben dem Titel. Es wechselt beim Blättern, z. B. Berg: Sonne · Gipfel ·
    Ski · Gondel · Flocke.
  - Leere Zustände zeigen ein Doodle mit kurzer Erklärung.
  - `SketchSkier`, `SketchCircle` und `SketchNote` dienen als Anmerkungen („dein bester Tag!“).
  - Erkennungszeichen: handgezogener Marker-Strich unter jeder großen Überschrift.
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
  - Anstehen ist Beere `#B8408F`, Warnungen dunkle Beere `#9A2F7A`; Rot nur für rote Pisten und Notfälle.
  - „Bewegung reduzieren“ schaltet Federn und Schieben ab.
- Gliederung iOS ab 4.0 (Android noch wie 3.5, siehe `history.md`):
  - **Heute**: Karte oder Pistenplan. Vor dem Start nur Wetter, Crew und Start; bei der Aufnahme Tempo groß und drei
    Werte, der Rest beim Hochziehen.
  - **Berg**: Übersicht · Pisten & Lifte · Navi.
  - **Verlauf**: Tage · Bestwerte.
  - **Profil**: Ich · Crew.
- Alle Werte in den Theme-Dateien, keine festen Farben/Größen in Bildschirmen.

## Referenz-Code
- iOS:
  - `DesignSystem/Theme.swift`, `Components.swift`, `Bold.swift`
  - `Doodles.swift` (Doodle, MarkerStroke, DoodleEmptyState)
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
