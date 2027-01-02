# KI-Technikanalyse

**Stand:** iOS 🟡 seit 4.97 (Build 146), auf GitHub gebaut · Android 🟡 seit 4.94 (Build 143.5), gebaut · beide noch
nicht am Berg und noch nie mit echtem Gemini-Schlüssel ausprobiert. Am 29.12.2026 gleichzeitig gebaut (Gregs Wunsch: Man braucht zwei Handys).

## Was es tut
Einer filmt, der andere fährt mit laufendem Skitag. Die App legt Video und Messwerte zeitlich übereinander, schickt beides an Gemini Helium
und zeigt, was schon klappt, was man verbessern kann und welche Übung dazu passt. iPhone und Android lassen sich mischen.

## Verhalten
- **Ort:** Heute → „Tools“ → „KI-Technikanalyse“ (seit 5.10, Gregs Wunsch vom 2.1.2027), davor Berg → Übersicht und bis 5.04 Einstellungen → Entwickler. Auf beiden auch über die Suche der Einstellungen.
- **Uhren:** Beim Öffnen der Seite vergleicht jedes Handy seine Uhr mit `time.google.com` (SNTP, 6 Messungen, die mit dem kürzesten Weg zählt).
  Neu nach 5 min, gültig 24 h. Ohne Abgleich geht alles weiter, mit Hinweis.
- **Filmen:** Kamera hinten, 1080p, 8 Mbit/s, **ohne Ton**, höchstens 60 s, mindestens 1 s, Zoom mit zwei Fingern (iOS höchstens 10-fach).
  Beginn = kleinster Wert von „jetzt minus schon aufgenommene Zeit“ (`StartEstimator`). Der Standort der Kamera kommt nur dazu, wenn er auf 30 m stimmt.
- **Freund auswählen** (iOS seit 4.99, Android seit 143.8, Gregs Wunsch vom 29.12.2026): Hast du Freunde hinzugefügt, stehen sie auf der Seite unter „Wen filmst du?“.
  Antippen öffnet gleich die Kamera. „Jemand anderen filmen“ filmt ohne Empfänger; auf der Clip-Seite lässt sich ein Freund nachträglich oder neu wählen.
- **Clip geht von selbst an den Freund:** Nach dem Filmen wird das Video auf 720p verkleinert und Ende-zu-Ende verschlüsselt über den Crew-Server geschickt
  (`../formats.md`, „Clips“), höchstens 64 MiB. Clip-Seite und Liste zeigen den Stand (geht gerade in %, wartet, geschickt, nicht verschickt mit Grund).
  Bricht das Netz ab, geht es beim fehlenden Stück weiter: von selbst nach 30 s, dann immer seltener bis 10 min, dazu beim Öffnen der App oder der Seite.
  Löscht man den Clip oder wählt jemand anderen, wird der halbe auf dem Server entfernt.
- **Ankommen:** Die App sieht nach, wenn sie oder die Seite geöffnet wird, und nach jedem Abgleich mit den Freunden (also auch in der Tasche, solange der Skitag läuft).
  Der Clip lädt von selbst, die eigene Uhr wird dabei verglichen, dann kommt „<Name> hat dich gefilmt“. Danach löscht ihn der Server, sonst nach 7 Tagen.
  Die Auswertung startet nicht von selbst. „Geschickt“ heißt: liegt vollständig auf dem Server, nicht: schon angekommen.
- **Alter Crew-Server ohne Clips:** Der Clip wartet auf dem Handy, bis der Server aktualisiert ist. Teilen als Datei geht weiter.
- **Clip von Hand weitergeben** (ohne Freundschaft): Teilen-Menü als Datei `.skiclip` (`../formats.md`). Als normales Video verschickt, geht die Startzeit verloren.
- **Normales Video** (iOS seit 4.98, Android seit 143.7, Gregs Wunsch): „Normales Video auswählen“ nimmt ein beliebiges Video aus der Mediathek bzw. Galerie,
  ohne zweites Handy und ohne Skitag. Der Ton wird entfernt, von längeren Videos zählt die erste Minute, unter 1 s geht nicht. Standardmäßig gibt es keine Suche nach einer
  Abfahrt, kein Verschieben und keine Messwerte, und nie „Clip schicken“. Gemini bekommt das Video mit eingerechneter Zeit und die Angaben
  und urteilt nur nach dem Bild. Datum in der Liste = wann es ausgewählt wurde. HDR wird zu normalen Farben. Angaben, Auswertung und Technikseite sind gleich.
- **Messwerte zum normalen Video** (iOS seit 5.00, Android seit 143.13, Gregs Wunsch vom 30.12.2026): Schalter „Meine Messwerte dazunehmen“ auf der Clip-Seite,
  **standardmäßig aus** (oft fährt darauf jemand anderer). Eingeschaltet sucht die App zur Aufnahmezeit aus der Videodatei die passende Abfahrt, danach läuft alles wie
  bei einem Skitracker-Clip, nur geht der Regler bis ±10 s. Passt keine Abfahrt, zählt nur das Bild. Ohne Aufnahmezeit (oft bei WhatsApp oder bearbeiteten Videos)
  bleibt der Schalter gesperrt; das gilt auch für Videos, die vor dieser Version ausgewählt wurden.
  Aufnahmezeit: Eintrag `com.apple.quicktime.creationdate` = Beginn; sonst die Zeit im Kopf der Datei, bei MOV als Beginn, bei MP4 als Ende (Android schreibt sie
  erst beim Beenden) minus Länge. Sie ist nur auf etwa eine Sekunde genau und stammt von der Uhr der Kamera. Zeitlupe und Zeitraffer passen nicht.
- **Passende Abfahrt:** die mit der größten Überlappung, mindestens 2 s (bei kurzen Clips die halbe Länge). Fehlt die Fusion, wird sie gerechnet
  (nicht am laufenden Tag). Ohne Schwungdaten (Akku-Profil unter „Technik“) bleibt das Tempo, ohne Abfahrt nur das Video.
- **Verschieben:** Regler ±3 s in 0,1-s-Schritten, falls Video und Messwerte nicht passen. Die Zeile unter dem Video zeigt die Werte zum Bild.
- **Angaben:** Snowboard oder Ski, vorderer Fuß, Können, Schnee, freie Notiz (höchstens 500 Zeichen). Piste, Schwierigkeit und Neigung füllt die App.
- **Was Gemini bekommt:** Video (720 Punkte kurze Seite) mit eingerechneter Datenleiste (Zeit, Schwung, Tempo, Kurvenlage), Diagramm von Tempo und
  Kurvenlage, Tabelle je Schwung, Kamerastandort relativ zum Fahrer, Angaben. Keine Rohdaten, keine Koordinaten, kein Name.
  Modell `gemini-helium`, 10 Bilder/s, Denkstufe hoch, `store: false`, Antwort nach festem Schema.
- **Zehen oder Fersen** folgt aus Kurvenrichtung und vorderem Fuß und stimmt nur, wenn man nicht switch fährt. Das steht auch in der Anfrage.
- **Technikseite:** Fazit, „Daran arbeiten“ und „Das klappt schon“ mit Sprung zur Stelle im Video, Tipp, Quelle (Video, Messung), Sicherheit, passende Übung
  aus dem Snowboard-Kurs, „Stimmt das?“. Eigene Messwerte stehen getrennt darunter.
- **Schlüssel:** Jeder trägt seinen eigenen Gemini-Schlüssel ein (Google erlaubt ihn erst ab 18). Er liegt nur im Schlüsselbund bzw. Android Keystore,
  nie in Clip, Backup, Protokoll oder Repo.
- **Netz:** Google nur auf Antippen, der Uhrenvergleich beim Öffnen dieser Seiten und wenn ein Clip ankommt, Clips über den Crew-Server nur mit Freunden. Das Video wird bei Google gleich nach der Auswertung gelöscht, auch nach
  „Abbrechen“; klappt das nicht, löscht Google es nach 48 h.
- **Speicher:** Clips liegen im privaten Ordner der App, nicht im Backup der Skitage.

## Referenz-Code
- iOS: `ios/Skitracker/Core/Coach/`, `Infrastructure/Coach/`, `Services/CoachService.swift`, `Features/Coach/`
- Android: `android/core/…/core/coach/`, `android/app/…/infrastructure/Coach*.kt`, `features/coach/`

## Plattform-Unterschiede
- Beindaten der Huawei Band (Verdrehung je Schwung) gibt es nur auf Android, und nur bei verlässlichem Abgleich mit dem Band.
- Clips im Hintergrund: Android sendet weiter, solange das System die App laufen lässt. iOS hält sie nach dem Sperren etwa eine halbe Minute später an, außer es
  läuft ein Skitag; der Rest geht beim nächsten Öffnen weiter. Größe nach dem Verkleinern: Android 5 Mbit/s, iOS bestimmt sie selbst (Vorgabe 1280 × 720).
- iOS filmt mit `AVCaptureSession` und rechnet mit AVFoundation und Core Image, Android mit CameraX und Media3.

## Tests
`SkitrackerTests/Coach/CoachTests.swift` und `core/src/test/…/coach/CoachTest.kt`: Uhr, Startzeit, Clip-Datei (auch ein Clip der anderen Plattform),
Zuordnung, Anfrage, Antwort, Fehlertexte; Android dazu der ganze Ablauf gegen einen Testserver.
`ClipExchangeTests.swift` und `ClipExchangeTest.kt`: Clip schicken und empfangen mit Server im Speicher (Abbruch, alter Server, anderer Empfänger, Löschen, beschädigte Stücke); am
29.12.2026 auch gegen den echten Server-Code mit `wrangler dev`, Android an iOS und zurück.
Am Gerät offen: Genauigkeit der Startzeit (beide Handys filmen eine Stoppuhr), Lage der Datenleiste hochkant und quer, echte Auswertung, WhatsApp-Weg.
