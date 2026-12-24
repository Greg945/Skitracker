import Foundation

/// Versionsstand der App, unten in den Einstellungen sichtbar.
/// Bei JEDER Änderung, die committet wird, erhöhen: `build` immer +1, `number` bei neuen Funktionen,
/// `date` und `changes` anpassen. `Tools/build_ipa.sh` schreibt Nummer und Build auch ins Info.plist.
enum AppVersion {
    static let number = "4.16"
    static let build = 53
    static let date = "24.12.2026"
    /// Was in dieser Version neu ist (kurz, für die Einstellungen).
    static let changes = [
        "4.16: Höhenmeter bergab zählen nur noch auf Ski: Gondel ins Tal, Auto und Skibus bleiben draußen",
        "4.15: Auto-Start löst jeden Morgen an der Talstation oder am Berg aus, auch wenn du in Ischgl oder Samnaun übernachtest",
        "4.14: Tag abspielen: Tagesablauf und Abfahrten-Zähler, Pausen laufen zehnmal so schnell",
        "4.14: „Bisherige Fahrten“ sieht aus wie ein Tag im Verlauf, Teilen-Bild im Kobalt-Stil",
        "4.13: „Wo die Zeit blieb“: jede Abfahrt Meter für Meter gegen deine beste auf derselben Piste, mit Abstand, Tempo und Stehzeit",
        "4.12: Bleibt ein Lift unterwegs stehen, bleibt es eine Liftfahrt (vorher zwei, mit falscher Wartezeit)",
        "4.11: Tacho reagiert bei gutem GPS sofort statt mit Verzögerung und mittelt nur, wenn das Signal schlecht ist",
        "4.11: Nach einem falschen Ort findet die Aufzeichnung nach 3 Punkten zurück, statt richtige Punkte zu verwerfen",
        "4.10: Skiurlaube im Verlauf: Summen, Tage im Vergleich, neue Pisten, Zeitaufteilung, Bestwerte und Teilen-Bild",
        "4.9: Notfall-Knopf auf Heute: dein Ort in Worten (Piste, Liftstation), Koordinaten, zuständige Pistenrettung, auch per Siri",
        "4.8: Tagesdetail „Daten“: Messqualität, Zeit je Tempo, GPS-Lücken, Abschnitte roh, Export als CSV und GPX",
        "4.8: Protokoll der Aufzeichnung (Einstellungen → Entwickler): GPS-Raten, Lücken, Neustarts, Akku und Berichte von iOS",
        "4.8: „Messung“ auf der Tafel zeigt während des Skitags, wie gut das GPS gerade ist",
        "4.7: Talfahrt mit der Gondel zählt nicht mehr als Abfahrt, Auto und Skibus nicht mehr als Lift oder Höchsttempo",
        "4.7: Sturz-Hinweis funktioniert jetzt auch in „Ausgewogen“ und „Akku-Sparer“ (vorher fehlten im Liegen die GPS-Punkte)",
        "4.7: Tacho bleibt beim Anhalten und ohne GPS nicht mehr auf dem letzten Tempo stehen, unmögliche Tempo-Sprünge zählen nicht",
        "4.7: Reißt die Aufzeichnung ab, kommt eine Mitteilung; mit Standort „Immer“ startet iOS die App von selbst neu",
        "4.7: Die App fragt beim ersten Skitag nach Mitteilungen, sonst kommen Sturz-Hinweis und Heimweg nie an",
        "4.6: Sprünge auf der Karte jeder Abfahrt, auch in den Profilen Technik und Maximal",
        "4.6: Auf der Karte des ganzen Tages steht deine Höchstgeschwindigkeit an der Stelle, wo du sie gefahren bist",
        "4.6: Neue Liste „Sprünge“ in jeder Abfahrt; antippen zeigt die Stelle auf der Karte",
        "4.6: Höhenprofil antippen zeigt das Tempo an dieser Stelle, auch beim ganzen Tag und auf der Karte",
        "4.5: Einstellungen durchsuchen: oben „Barometer“, „Akku“ oder „Sensor“ eintippen",
        "4.5: Testmodus, Sensor-Labor und die anderen Entwickler-Werkzeuge stehen wieder fest in den Einstellungen",
        "4.5: Das Barometer ist jetzt von Haus aus aus, die Höhe kommt aus dem GPS (umschaltbar)",
        "4.5: „Tag korrigieren“ rechnet einen Tag ohne Barometer oder als Test beim Gehen neu, rücknehmbar",
        "4.5: „Maximal“ steht direkt bei den Akku-Profilen",
        "4.4: Höhe und Tempo genauer: ungenaues GPS lässt die Höhe nicht mehr stehen, ein Neustart der App zählt keine falschen Höhenmeter, höchster Punkt ohne schlechten Startwert, keine falschen Tempospitzen",
        "4.4: Neuer Schalter „Barometer benutzen“: ausgeschaltet kommt die Höhe nur aus dem GPS, wie bei Android-Handys ohne Barometer",
        "4.4: Ohne Barometer zählt „Heute“ die Lifte richtig, auch bei gedrosseltem GPS und nach einem Funkloch",
        "4.3: Freunde antippen und ihr Profil sehen: heute, Winterwerte und Kopf an Kopf",
        "4.3: Crew-Karten hin- und herschicken entfällt, die Werte kommen von selbst (abschaltbar mit „Meine Werte zeigen“)",
        "4.3: Eigenes App-Symbol: Berg mit Skispur",
        "4.2: Der Update-Knopf bietet immer die neueste Version an (sieht beim Öffnen der Einstellungen nach)",
        "4.2: Karte und Pistenplan im Vollbild (Knopf neben dem Umschalter)",
        "4.2: Sonne wieder mit eigenem Knopf direkt auf Karte und Pistenplan",
        "4.2: Navi: Startort frei wählen (mein Standort, Punkt auf der Karte, Lift, Piste oder Hütte)",
        "4.1: Heutige Fahrten zeigen schon unterwegs die richtige Piste statt „Abseits“",
        "4.1: Datumsangaben überall auf Deutsch; Spitze und schnellster Punkt einer Abfahrt zeigen dieselbe Zahl",
        "4.1: Texte bei nur einer Abfahrt richtig („1 Abfahrt“ statt „1 Abfahrten“)",
        "4.1: Navi zu Hütten, „Nächste Hütte“ und „Nächstes WC“; Hütten auch als Treffpunkt der Crew",
        "4.1: Abfahrt im Vergleich mit deiner Bestzeit auf derselben Piste",
        "4.1: Heimweg: kein Fehlalarm mehr im Lift, führt immer ganz ins Tal",
        "4.1: Sturz-Hinweis verschwindet von selbst, wenn du weiterfährst; die Crew bekommt dann keinen Fehlalarm",
        "4.1: Sperrbildschirm: weniger Meldungen im Lift, hält auch über lange Skitage",
        "4.1: Verlauf und Profil öffnen auch nach vielen Skitagen sofort",
        "Aufgeräumt: weniger Unterseiten, Einstellungen nur über das Zahnrad, Heute zeigt vor dem Start nur Wetter, Crew und Start",
        "Beim Fahren: Tempo groß und drei Werte, der Rest beim Hochziehen",
        "Sperrbildschirm: Tempo und Höchsttempo während des Skitags",
        "Berg: welche Lifte und Pisten offen sind, Wetter je Stunde, Lawinenstufe",
        "Letzter Heimweg: bis wann du spätestens losmusst, mit Erinnerung",
        "Navi spricht, führt zu Freunden und umfährt Geschlossenes",
        "Crew: Treffpunkt ausmachen; antwortest du nach einem Sturz nicht, bekommen deine Freunde Bescheid",
        "Rückblick nach jedem Skitag, Tag korrigieren (z. B. Heimfahrt abschneiden), automatisches Backup",
        "Verlauf nach Wintern, Höhenmeter und Pisten überall gleich gezählt",
        "Updates direkt in den Einstellungen suchen",
        "3.5: Sonne: nachts kein Wolken-Hinweis mehr, Sonnendauer als „3 h 40 min“",
        "3.5: Live-Crew: Freunde per QR-Code oder Link einladen und euch gegenseitig live auf Karte und Pistenplan sehen, auch mit Android, ohne Konto und verschlüsselt",
    ]

    static var display: String { "\(number) (Build \(build))" }
}
