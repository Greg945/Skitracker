# Prüfliste für die Versionen ab 4.7

Alles ab 4.7 (Build 44) entstand ohne iPhone. Seit 25.12.2026 (4.81) sind die Unit-Tests am iPhone grün und 25 Bildschirme als Bild angesehen
(im Testspeicher gezeichnet, ohne Antippen). Bedienung, UI-Tests, B und C sind offen. 4.81 ist auf Gregs Wunsch veröffentlicht. Reihenfolge: A, B, dann veröffentlichen, C am ersten Skitag. Erledigtes hier abhaken.

## A. Claude, sobald das iPhone angeschlossen und entsperrt ist

- [x] (25.12.2026, 4.81: 439 grün) Alle Unit-Tests am iPhone (`CLAUDE.md`, „Tests am iPhone“), Fehler beheben. Neu sind vor allem: `DownhillRidesTests`,
      `RecordingQualityTests`, `EmergencyLocatorTests`, `SkiTripTests`, `RunDuelTests`, `RunAnnouncementTests`, dazu neue Fälle in
      `PowerPolicyTests`, `AutoSaveTests`, `TrackingServiceTests`, `VerticalEstimatorTests`, `RoutingAndCrewTests`, `SeasonTests`.
- [ ] Vor dem ersten Start: Backup der App-Daten vom iPhone holen. 4.19 wertet alle gespeicherten Tage neu aus; danach Höhenmeter und Anzahl der
      Abfahrten einiger Tage mit vorher vergleichen.
- [ ] Einstellungen → Entwickler → „Auswertung prüfen“ → „Alle prüfen“: alle Tage mit Sollwerten grün, eigene Rohdaten ansehen.
- [ ] Einmal mit dem Replay `ischgl_real_day` durchspielen und dabei ansehen:
  - Heute: Restzeit im Lift, „Abfahrt n“ im Lift mit kleinem Tempo (Wechsel Piste ↔ Lift ruhig?), Tafel hochgezogen („Messung“, Akku), Notfall-Knopf
  - Karte: Piste antippen, Karte dahinter verschieben, andere Piste antippen, Blatt groß ziehen und schließen; dasselbe auf dem Pistenplan
  - Bei offenem Pistenblatt den Notfall-Knopf drücken und `-simulateFall` starten: Beides muss sofort erscheinen
  - Berg → Pisten & Lifte → „Pisten vergleichen“ (passen die vier Knöpfe in die Breite?)
  - Kleine Tafel mit ausgeschaltetem Standort: Der Hinweis steht über der Zeile und lässt sich antippen
  - Berg → Pisten & Lifte → Piste → „Auf der Karte“: Blatt geht zu, Heute zeigt die Piste mit neuem Blatt; dasselbe aus Verlauf → Tag → Piste
  - Im Skigebiet: Piste antippen → „Hinführen“ startet die Navi
  - Im Lift: Zeile „Oben“ mit den Pistennummern (passen sechs in die Breite? stimmen sie?); Lift antippen → „Pisten ab der Bergstation“
  - Einstellungen → Entwickler → „Erkennung ausprobieren“: Regler ziehen (flüssig?), Tag wechseln, Bericht teilen
  - Während der Abfahrt: Pistennummer neben „Auf der Piste“ (springt sie hin und her?)
  - Berg → Pisten & Lifte → „Fortschritt auf der Karte“: umschalten, Piste antippen; sind die blassen Linien blass genug?
  - Pistenblatt: Höhenprofil (Farben, Antippen und Ziehen), bei Piste 1 oder 13 auch „Teil 2“
  - Nach dem Beenden: „Ganzen Tag ansehen“ öffnet den Tag
  - Tagesdetail: Piste auf der Karte antippen (markiert, Karte beweglich, Tagesblatt klein und danach wieder groß), dann „Teilen“ bei offenem Pistenblatt
  - Tagesdetail: Einordnung unter den Höhenmetern, Reiter „Daten“ mit „Spitze geprüft“ (passt die Tabelle in die Breite?), Export
  - Abfahrt: „Wo die Zeit blieb“ · Verlauf: Urlaube · Berg → Navi: Runde über neue Pisten · Tag abspielen · Teilen-Bild
- [ ] UI-Tests, wenn Platz für den Runner ist (höchstens 3 Apps mit kostenloser Signatur).

## B. Zu Hause, zusammen mit Greg (5 Minuten)

- [ ] Einstellungen → Entwickler → „Auswertung prüfen“ mit „Härtetest“: Beim echten Tag alle Stufen „3 von 3“? Wie lange dauert es?
- [ ] GPX-Datei aus einer anderen Ski-App übernehmen (Einstellungen → Deine Skitage sichern); dieselbe noch einmal: „war schon da“?
- [ ] Einstellungen → „Startklar?“ öffnen: Stimmen alle Punkte? Alles Rote beheben.
- [ ] Einstellungen → Automatik & Sicherheit → „Nach Abbruch weiter aufzeichnen“ einschalten (Standort „Immer“).
- [ ] Standort für Skitracker ausschalten: Warnung auf Heute, Skitag startet nicht. Danach wieder einschalten.
- [ ] „Abfahrt im Lift ansagen“ einschalten, Replay laufen lassen, iPhone sperren: Kommt die Stimme, wird Musik leiser und wieder laut?
- [ ] Siri: „Wie war meine letzte Abfahrt in Skitracker“ und „Notfall mit Skitracker“.

## C. Am Berg

Einzelheiten und was bei Problemen zu tun ist: `PLAN.md`, Abschnitt Risiken.

- [ ] Reißt die Aufzeichnung ab? Tagesdetail → Daten → Lücken, und das Protokoll des Tages
- [ ] Höhe ohne Barometer an bekannten Stellen (Idalp 2320 m, Greitspitz 2872 m)
- [ ] Hüttenpause: Tag läuft weiter, Abfahrt danach ist von Anfang an da
- [ ] iPhone einmal tief in Jacke oder Rucksack: Stimmen Abfahrten und Lifte trotzdem? Zahl der verworfenen Orte notieren. Kommt auf „Heute“ der Hinweis zum schlechten Empfang, und nicht im Lift?
- [ ] Navi: Ankunftszeit in der Vorschau und auf der Leiste mit der Uhr vergleichen; am Nachmittag ein Ziel wählen, dessen Lift bald schließt (Warnung?)
- [ ] Lift: Erscheint sein Name bald nach dem Einsteigen, und bleibt es in der Silvrettabahn ab der Mittelstation bei A1 (nicht Fimbabahn)?
- [ ] Eine echte Wartezeit stoppen und abends unter Berg → Pisten & Lifte → Lifte vergleichen
- [ ] Restzeit im Lift mit der Uhr vergleichen
- [ ] „Akku reicht bis“ mittags notieren, abends vergleichen
- [ ] Auto-Start an der Talstation, falls eingeschaltet
