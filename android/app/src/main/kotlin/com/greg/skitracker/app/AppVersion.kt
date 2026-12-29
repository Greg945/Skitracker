package com.greg.skitracker.app

/**
 * Versionsstand der Android-App. Seit 23.12.2026 (Gregs Wunsch) **gleich wie iOS**: `NUMBER` und `BUILD` sind die des
 * iOS-Commits, auf dessen Stand Android gerade ist (beim Sync je übernommenem Commit dessen iOS-Nummern).
 * Reine Android-Commits zwischen zwei Syncs zählen `PATCH` hoch (Anzeige „Build 39.1“); ein Sync setzt `PATCH` auf 0.
 * `versionCode` in app/build.gradle.kts = BUILD * 100 + PATCH, damit jedes Update größer ist; `versionName` = NUMBER.
 * Bei JEDEM Commit unter android/ anpassen, dazu `date` und `changes`. Regeln: SYNC.md → „Versionsnummern“.
 */
object AppVersion {
    const val NUMBER = "4.94"
    const val BUILD = 143
    /** Reine Android-Änderungen seit dem letzten Sync. */
    const val PATCH = 7
    const val DATE = "29.12.2026"

    /** Neuerungen einer Version. */
    data class Release(val version: String, val changes: List<String>)

    /** [changes] nach Version zusammengefasst; „Wie iOS 4.82: …“ gehört zu 4.82, ohne Angabe zur Zeile davor. */
    val releases: List<Release> by lazy {
        val prefix = Regex("^(?:Wie iOS )?(\\d+\\.\\d+)(?: und \\d+\\.\\d+| bis \\d+\\.\\d+)?:\\s*")
        val out = mutableListOf<Pair<String, MutableList<String>>>()
        for (change in changes) {
            val match = prefix.find(change)
            val version = match?.groupValues?.get(1) ?: out.lastOrNull()?.first ?: NUMBER
            val text = if (match == null) change else change.removeRange(match.range)
            if (out.lastOrNull()?.first == version) out.last().second += text else out += version to mutableListOf(text)
        }
        out.map { Release(it.first, it.second) }
    }

    /** Was in dieser Version neu ist (kurz, für die Einstellungen). */
    val changes = listOf(
        "4.94: „Nach Update suchen“ findet jetzt auch Android-Versionen auf GitHub, auch reine Korrekturen",
        "4.94: KI-Technikanalyse: Auch ein normales Video aus der Galerie auswerten, dann ohne Messwerte",
        "4.94: KI-Technikanalyse zum Ausprobieren (Einstellungen → Entwickler): Einer filmt, einer fährt, Gemini vergleicht Video und Messwerte",
        "4.94: Band-Test: ruhiger Stand wird besser gemittelt, „Heute“ zeigt das Profil „Maximal“ an, solange der Test an ist",
        "4.94: Band-Test erkennt selbst, wie das Band am Bein sitzt, und nennt die Verzögerung ehrlicher",
        "4.94: Einstellungen → Entwickler → Band-Test: Handy und Huawei Band gleichzeitig aufzeichnen und vergleichen (zum Ausprobieren)",
        "4.94: Unmögliche GPS-Werte zählen nicht mehr: Ortssprünge, falsches Tempo über mehrere Sekunden und Sprünge in der Höhe",
        "4.94: Vollbild ist wirklich nur noch die Karte und ein Kreuz zum Schließen, auch beim Pistenplan",
        "4.93: Navi: Startort lässt sich auf der Karte antippen",
        "4.93: Pistenplan: Knopf im Kartenmenü springt zu deinem Standort",
        "4.93: Musik wird leiser, solange die Navi spricht",
        "4.93: Einstellungen → Entwickler: Sensor-Labor mit Live-Kurven, Hangneigung und CSV, dazu die Replay-Diagnose",
        "4.92: Restaurants: Zehn weitere Speisekarten, abgelesen von Fotos in Google Maps. Das Jahr steht dabei, weil manche Preise schon älter sind",
        "4.92: Länge, Höhe, Gefälle und Fahrzeit einer Piste gelten für die längste durchgehende Abfahrt, nicht mehr für alle Varianten zusammen",
        "4.92: „Pisten & Lifte“ bleibt nach einem Blick auf eine Piste an derselben Stelle stehen",
        "4.91: Restaurants: Der Schnitzelindex zeigt, was das günstigste Schnitzel mit Pommes kostet, und sortiert die Liste danach",
        "4.91: Restaurants: „Webseite“ öffnet die deutsche Seite",
        "Wie iOS 4.91: Bestzeit, Krone und Durchschnitte einer Piste zählen nur noch, wenn du sie fast ganz gefahren bist (mindestens 80 %)",
        "4.90: Neu unter Berg → Übersicht: Restaurants mit Speisekarten, Öffnungszeiten und wo es wegen Après-Ski laut wird, auch ohne Netz",
        "4.90: Kartenmenü: „Standort“ fährt jetzt sofort zu dir, auch wenn das Handy still liegt",
        "4.90: Das offene Kartenmenü verdeckt die Tafel nicht mehr, und die farbigen Köpfe reichen bis unter die Statusleiste",
        "4.90: Snowboard lernen: Die Spitze vom Board und der belastete Schuh sind wieder kräftig grün",
        "4.90: Findet die Navi keinen Weg, steht dabei, zu welchem Ziel",
        "4.90: Gleicher Stand wie iOS 4.90. Beim Sturz-Hinweis steht keine Warnung mehr, dass der Standort alt ist",
        "Wie iOS 4.89: Nach „Skitag beenden“ läuft die Auswertung im Hintergrund, die App bleibt dabei bedienbar",
        "Wie iOS 4.89: Restaurants und WCs sind auf der Karte eingezeichnet und lassen sich einzeln ein- und ausblenden",
        "Wie iOS 4.89: Piste, Lift, Restaurant oder WC antippen und mit „Hierhin navigieren“ gleich hinführen lassen",
        "Wie iOS 4.89: Alle Kartenknöpfe stecken in einem einzigen Knopf, der beim Antippen ausfährt; Karte und Pistenplan wechselt man oben links",
        "Wie iOS 4.86 bis 4.88: Farben wie auf einem alten Skiplakat (Nachtblau, Rot, Eisblau, Tannengrün), leichte Verläufe und ein neues App-Symbol",
        "4.85: Snowboard lernen: Beim Sturz nach vorne sieht man das Kippen von Anfang an",
        "4.85: Snowboard lernen: Auf den Zehen bleibt der Oberkörper aufrecht, der Pfeil zum Tal ist immer zu sehen",
        "4.85: Snowboard lernen: zwölf neue Übungen zum Üben und für danach, von Kanten fühlen bis Carven, Ollie und 180",
        "4.85: Snowboard lernen: Gewicht und Kante stehen gleich herum wie in der Animation, viele Übungen gibt es für beide Kanten",
        "4.85: Snowboard lernen: Die Schilder an den Kanten passen jetzt immer zum Satz darunter, die Animationen laufen flüssiger",
        "4.85: Snowboard lernen: Der Sturz ist deutlicher und zeigt jetzt auch den Sturz nach vorne mit Aufstehen über die Knie, dazu glatte Spuren und Schilder „Zehen hoch“",
        "4.85: Snowboard lernen: zehn Übungen für den ersten Tag mit Animation, unter Berg → Übersicht",
        "4.85: Strecke genauer, wenn das Handy langsames Tempo zu niedrig misst",
        "4.85: Test beim Gehen: Das GPS läuft auch bergauf voll weiter, vorher fehlten dort Stücke des Weges",
        "Wie iOS 4.85: Zeiten stehen mit „min“ da statt wie eine Uhrzeit, das Höchsttempo ist überall dieselbe Zahl, die Karte bleibt an langen Tagen flüssig",
        "Wie iOS 4.85: Sprünge werden auch in der Tasche erkannt, und der Skitag zeigt die drei längsten",
        "Wie iOS 4.84: Zielsuche findet die genaue Nummer zuerst und merkt sich die letzten Ziele, Skitage nach Monaten, eigene Sterne in der Pistenliste",
        "Wie iOS 4.83: Sterne gleich nach der Abfahrt vergeben, Einstellungen in klaren Gruppen, Pistenblatt auf drei Seiten, aufgeräumte Karte und Crew-Seite",
        "Wie iOS 4.82: Pisten Sterne, Eigenschaften und einen Kommentar geben, den Zustand melden und sehen, was deine Crew sagt",
        "Wie iOS 4.81: Karten öffnen mit dem ganzen Skigebiet, die Tagesspur liegt frei über dem Blatt",
        "Wie iOS 4.80: Die Runde über neue Pisten bleibt beim gewählten Können",
        "Wie iOS 4.79: Der Sturz-Hinweis klappt auch mit schlechtem oder ausgefallenem GPS nach dem Sturz",
        "Wie iOS 4.78: Eine Schlange, die in Schritten vorrückt, zählt als ein Anstehen",
        "Wie iOS 4.77: Skitage aus anderen Apps als GPX übernehmen",
        "Wie iOS 4.76: Den Lift kurz nach dem Einsteigen erkennen, nie den daneben",
        "Wie iOS 4.75: Höhenmeter bergab eines Tages sind immer die Summe seiner Abfahrten",
        "Wie iOS 4.74: Die Navi sagt an, wenn ein Lift auf dem Weg zu früh schließt",
        "Wie iOS 4.73: Ankunftszeit auf der Route und Warnung, wenn ein Lift vorher schließt",
        "Wie iOS 4.72: Stehen und schlechtes GPS erzeugen keine falschen Höhenmeter mehr",
        "Wie iOS 4.71: Tippt man im Skitag auf eine Piste, macht das Tagesblatt der Karte Platz",
        "Wie iOS 4.70: Hinweis, wenn der GPS-Empfang beim Fahren länger schlecht ist",
        "Wie iOS 4.69: Härtetest mit schlechtem Empfang, bessere Höhe bei schlechtem GPS",
        "Wie iOS 4.68: Liftfahrten werden auch am Ort auf der Trasse erkannt",
        "Wie iOS 4.67: Aufzeichnen und Erkennen klappt auch bei sehr schlechtem GPS",
        "Wie iOS 4.66: „Startklar?“ prüft am Abend davor, ob ein Skitag vollständig aufgezeichnet würde",
        "Wie iOS 4.65: Die Navi plant neu, wenn auf der Route etwas schließt",
        "Wie iOS 4.64: Gefälle an der schnellsten Stelle und geschätztes Tempo entlang des Hangs",
        "Wie iOS 4.63: Fortschritt auf der Karte; Geschlossenes ist auf der Karte blass",
        "Wie iOS 4.62: Heute zeigt die Nummer der Piste, auf der du gerade bist",
        "Wie iOS 4.61: Entwickler: Schwellwerte der Erkennung an einem gespeicherten Tag ausprobieren",
        "Wie iOS 4.60: Im Lift steht, welche Pisten oben losgehen; Lifte und Pisten sind verbunden",
        "Wie iOS 4.59: Vom Pistenblatt direkt hinführen lassen oder auf die Karte",
        "Wie iOS 4.58: Der dringendste Hinweis steht auch auf der kleinen Tafel",
        "Wie iOS 4.57: Die Routen-Vorschau zeigt das steilste Stück jeder Piste",
        "Wie iOS 4.56: Pisten vergleichen nach steilstem Stück, Länge, Höhe und ohne Flachstück",
        "Wie iOS 4.55: Schrift auf Pistenfarben und violetten Flächen besser lesbar",
        "Wie iOS 4.54: Pistenblatt halb über der Karte, sie bleibt bedienbar, die angetippte Piste ist hervorgehoben",
        "Wie iOS 4.53: Höhenprofil für jede Piste mit Steilheit, steilstem Stück und Flachstück",
        "Wie iOS 4.52: Kleine Schrift besser lesbar, höchstens zwei Hinweise auf der Tafel, der Rest auf Antippen",
        "Wie iOS 4.50: Einstellungen → Entwickler → „Auswertung prüfen“ testet die Auswertung an allen Replays.",
        "Wie iOS 4.49: Ein offener Sturz-Hinweis übersteht einen Neustart der App.",
        "Wie iOS 4.48: Warnung bei wenig Speicher, fehlgeschlagenes Sichern wird wiederholt.",
        "Wie iOS 4.47: Beim Einspielen eines Backups bleibt die App bedienbar.",
        "Wie iOS 4.46: Niedrigere Tafel im Lift und in der Pause, Tempo dort in einer Zeile.",
        "Wie iOS 4.45: Die Heimweg-Erinnerung kommt auch noch, wenn es schon knapp ist.",
        "Wie iOS 4.44: In GPS-Löchern zählt die Strecke, begrenzt durch die Luftlinie; „Ø in Bewegung“ bleibt richtig.",
        "Wie iOS 4.43: Einstellungen zeigen, ob die Aufzeichnung nach einem Abbruch weitergehen kann.",
        "Wie iOS 4.42: Die Crew sieht den Ort eines unbeantworteten Sturzes weiter.",
        "Wie iOS 4.41: Ein unbeantworteter Sturz hält den Skitag und die Position für die Crew offen.",
        "Wie iOS 4.40: Nicht lesbare Tage im Backup werden gemeldet statt leer angelegt.",
        "Wie iOS 4.39: Pisten des laufenden Skitags zählen gleich als gefahren.",
        "Wie iOS 4.38: Kurzbefehl „Letzte Abfahrt“ (lange auf das App-Symbol drücken), zeigt und liest die letzte fertige Abfahrt vor.",
        "Wie iOS 4.37: Ein vergessener Tag endet am Abend nach 4 Stunden ohne Bewegung.",
        "Wie iOS 4.36: Das Tagesdetail ordnet den Tag im Winter ein.",
        "Wie iOS 4.35: Vorhersage, wie lange der Akku reicht, mit Warnung.",
        "Wie iOS 4.34: Letzte Abfahrt auf der Tafel im Lift, beim Anstehen und in der Pause.",
        "Wie iOS 4.33: Daten → Spitze geprüft, je Abfahrt Doppler gegen Orte.",
        "Wie iOS 4.32: Beim Start ohne Skitag wird der Wecker der Abbruch-Wache abgebaut.",
        "Wie iOS 4.31: Ansage der letzten Abfahrt im Lift (Einstellungen → Am Berg, Standard aus).",
        "Wie iOS 4.30: Auto-Stopp endet nicht mehr gleich nach einem Neustart der App, liegen gebliebene Tage behalten ihre Werte.",
        "Wie iOS 4.29: Ein offener Tag von gestern wird abgeschlossen statt fortgesetzt.",
        "Wie iOS 4.28: Ortswechsel weckt das GPS auch aus der Pause.",
        "Wie iOS 4.27: Späte Hütte beendet den Tag nicht mehr, Mitteilung bei Auto-Stopp, Erinnerung bei vergessenem Tag.",
        "Wie iOS 4.26: Die Runde über neue Pisten achtet auf Betriebsschluss und Heimweg.",
        "Wie iOS 4.25: Abschnitte werden an langen Tagen viel schneller erkannt, mit denselben Ergebnissen.",
        "Wie iOS 4.24: Runde über noch nicht gefahrene Pisten (1, 2 oder 3 Stunden), schnellste neue Piste nach Fahrzeit.",
        "Wie iOS 4.23: Navigation plant während einer Liftfahrt nicht mehr neu, der Lift zählt als auf der Route.",
        "Wie iOS 4.22: Hinweis, wenn der Standort fehlt oder nur ungefähr ist, statt einen leeren Tag aufzuzeichnen.",
        "Wie iOS 4.21: Der Sturz-Hinweis übersteht einzelne GPS-Sprünge im Liegen.",
        "Wie iOS 4.20: Im Lift zeigt „Heute“ Name, Balken und Restzeit bis zur Station.",
        "Wie iOS 4.19: Nach einem Update werden gespeicherte Tage im Hintergrund neu ausgewertet, die neuesten zuerst.",
        "Wie iOS 4.18: GPS-Höhe am Geländemodell angelehnt (wichtig für Handys ohne Barometer), Höhenmeter live und am Tagesende aus der geglätteten Höhe.",
        "Wie iOS 4.17: Das vollständigste automatische Backup bleibt immer liegen.",
        "Wie iOS 4.16: Die Tagessummen zählen nur Skifahren, ohne Gondel ins Tal und ohne Autofahrten.",
        "Wie iOS 4.15: Auto-Start an den Talstationen und Drehkreuzen am Berg, höchstens einmal am Tag zwischen 7 und 15 Uhr.",
        "Wie iOS 4.14: Tag abspielen spult Pausen zehnmal so schnell, zeigt das Tagesband und die Abfahrten bis zur Uhrzeit; Teilen-Bild auf Kobalt.",
        "Wie iOS 4.13: Eine Abfahrt Meter für Meter mit der besten auf derselben Piste vergleichen („Wo die Zeit blieb“).",
        "Wie iOS 4.12: Bleibt ein Lift unterwegs stehen, bleibt es eine Liftfahrt statt zwei mit Anstehen dazwischen.",
        "Wie iOS 4.11: Tempo wird nach seiner gemeldeten Genauigkeit geglättet; nach einem falschen Ort findet die Aufnahme zurück, ohne Strecke dazuzuzählen.",
        "Wie iOS 4.10: Skiurlaube im Verlauf mit Summen, Tagen im Vergleich, neuen Pisten, den besten Momenten und Teilen-Bild.",
        "Wie iOS 4.9: Notfall-Seite (rotes Kreuz auf „Heute“ oder Kurzbefehl) mit Ort in Worten, Koordinaten und der zuständigen Pistenrettung; der Sturz-Hinweis zeigt dasselbe.",
        "Wie iOS 4.8: Tagesdetail → Daten zeigt die Messqualität, Lücken und Abschnitte roh, Export als CSV und GPX; Protokoll der Aufzeichnung (auch warum Android die App beendet hat); Messwerte auf der großen Tafel",
        "Wie iOS 4.7: Talfahrt mit der Bahn zählt als Liftfahrt, Auto und Skibus weder als Lift noch als Abfahrt; unmögliche Tempo-Sprünge zählen nicht, der Tacho sinkt ohne GPS; Sturz-Hinweis in allen Profilen; Mitteilung, wenn die Aufzeichnung abreißt",
        "Wie iOS 4.6: Sprünge auch auf der fusionierten Bahn und als Liste je Abfahrt, die Karte des ganzen Tages zeigt nur die Spitze; Höhenprofil antippen zeigt Tempo, auch im Höhenverlauf des Tages",
        "Wie iOS 4.5: Einstellungen durchsuchen; Barometer standardmäßig aus; „Tag korrigieren“ rechnet einen Tag ohne Barometer oder als Test beim Gehen neu",
        "Höhe und Tempo genauer: ungenaues GPS lässt die Höhe nicht mehr stehen, ein Neustart der App zählt keine falschen Höhenmeter, höchster Punkt ohne schlechten Startwert, keine falschen Tempospitzen",
        "Wie iOS 4.4: Schalter „Barometer benutzen“ (Einstellungen → Aufzeichnung); ein Funkloch im Lift teilt ihn nicht mehr, Live-Zählung mit GPS-Höhe geglättet",
        "Wie iOS 4.3: Freund antippen zeigt sein Profil mit Heute, Winter und Kopf an Kopf; Werte kommen von selbst über die Crew (abschaltbar), keine Crew-Karten mehr; neues App-Symbol",
        "Update-Suche: beim Öffnen der Einstellungen frisch, beim App-Start stündlich; eine gefundene Version bleibt stehen",
        "Wie iOS 4.2: Vollbild auf Heute, Startort fürs Navi frei wählbar (Station, Piste oben, Hütte); Versionsnummern jetzt gleich wie auf iOS",
        "Heimweg-Hinweis auch auf Heute",
        "Aufbau wie iOS 4.0: weniger Unterseiten, Winter-Auswahl, Rückblick nach dem Skitag, Pistenplan auf Heute",
        "Crew-Treffpunkt und Hinweis, wenn ein Freund nach einem Sturz nicht antwortet",
        "Stundenwetter am Berg mit Hinweis (Böen, Sicht, Neuschnee); Bestzeit-Vergleich je Piste; automatisches Backup nach Downloads/Skitracker; Update-Suche; Tempo und Spitze in der Mitteilung",
        "Berg: offene Lifte und Pisten, Lawinenstufe, letzter Heimweg mit Erinnerung; Navi mit Ansagen, nächste Hütte/WC, meidet Geschlossenes",
        "Skitag korrigieren: Anfang/Ende abschneiden, Abschnitte umstellen; Pisten der fertigen Abfahrten schon während der Aufnahme; Sturz-Hinweis verschwindet beim Weiterfahren; neu gewähltes Navi-Ziel bleibt; „1 Abfahrt“ in der Einzahl",
        "Pisten-Video zeigt jetzt das Bild (vorher nur Ton, der Player war 0 Pixel hoch)",
        "Sonne: nachts kein Wolken-Hinweis mehr, Sonnendauer als „3 h 40 min“",
        "Sonne auf den Pisten: Karte und Pistenplan zeigen, wo gerade Sonne ist, Pisten-Detail die Sonnenzeiten von heute, Zeitregler für jede Uhrzeit",
        "Pisten-Detail: Video der Piste, spielt nur den Ausschnitt dieser Piste im YouTube-Player (61 von 77 Pisten)",
        "Schwungradius und Kurvenlage genauer; reagiert das Barometer nicht, beginnt die nächste Aufnahme gleich mit GPS-Höhe",
        "Live-Crew: Freunde per QR-Code oder Link einladen und euch gegenseitig live auf Karte und Pistenplan sehen, auch mit iPhones, ohne Konto und verschlüsselt",
        "Schwünge genauer (Kurvenlage, Radius, Dauer), weil die fusionierte Bahn gleichmäßig 25 Punkte pro Sekunde hat",
        "Ohne Barometer zählen Pausen keine Höhenmeter mehr, Umschalten der Höhenquelle ganz ohne Sprung",
        "Sensoren live: neue Karte „Höhe für die Auswertung“ mit Quelle (Barometer/GPS), k und Restfehler",
        "Entwickler: Fusion A/B vergleicht Rotationsvektor und Gyroskop an einer echten Abfahrt, beide als CSV",
        "Navi: Standorte außerhalb des Skigebiets werden ignoriert (vorher sprang die Anzeige daheim aufs Ziel und plante dauernd neu)",
        "Tagesdetail neu: Karte mit ziehbarem Blatt, Unter-Tabs Übersicht · Abfahrten · Schwünge · Sprünge · Gebiet, gewählte Abfahrt als schwebende Karte mit Höhenprofil",
        "Heute: Tafel mit Unter-Tabs Live · Fahrten · Technik, Balken je Abfahrt in Pistenfarbe, „Maximal für heute“ direkt auf der Tafel",
        "Neues Design „Kobalt & Violett“: vier Tabs (Heute, Berg, Verlauf, Profil), Sticker-Karten, Doodles, Navi zu Lift oder Piste, Crew mit Rangliste und Abzeichen",
        "Abfahrt: „Rhythmus“ in Prozent (100 % = gleichmäßig) statt fälschlich in Sekunden",
        "Fusion je Abfahrt (Technik/Maximal), Schwünge mit Karte nach Kurvenlage, CSV/GPX-Export, Pläne für Genauigkeit & Akku, „Maximal für heute“, automatisch sparen, Rohdaten-Speicher",
        "Navigation im Skigebiet (Pisten nur bergab, Lifte, Fortschritt), Crew-Karten zum Tauschen, Pisten-Fortschritt mit Meilensteinen",
        "Sensorfusion je Abfahrt (Bahn mit 25 Hz aus GPS, Barometer und Bewegungssensoren), Schwunganalyse mit Radius und Kurvenlage, Geländemodell",
        "Höhe neu: Barometer wird laufend gegen GPS geprüft, bei blockiertem Barometer zählt GPS, nach dem Tag werden die Höhenmeter nachgerechnet; Rohdaten der Bewegungssensoren, Sensorpläne je Akku-Profil (neu: Technik), Kurvenlage live",
        "Handys ohne Barometer: Höhenmeter aus GPS zählen erst ab 8 m Änderung, sonst zählt das GPS-Rauschen mit (bis zu 16 % zu viel)",
        "Erste vollständige Android-Version, portiert vom iPhone-Stand 2.0 (Build 9)",
        "Heute: Skitag aufzeichnen mit Karte, Live-Tempo, Abschnitten, Technik-Analyse, Wetter und Sturz-Hinweis",
        "Saison, Skitage, Abfahrts-Analyse mit Heatmap und Höhenprofil, Rekorde, Pisten-Sammlung, Wartezeiten",
        "Berg: Karte, Pistenplan, Pisten- und Lift-Details",
        "Tag abspielen, Teilen-Bild, Backup (gleiches Format wie iPhone)",
        "Einstellungen: Akku-Profile, Auto-Start per Mitteilung, Auto-Stopp, Testmodus, Sensoren live",
    )

    val display: String get() = "$NUMBER (Build $BUILD" + (if (PATCH > 0) ".$PATCH" else "") + ")"
}
