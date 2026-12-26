# Restaurants mit Speisekarten

**Stand:** iOS ⏳ · Android ✅ seit 4.90 (Build 139.3)

## Was es tut
Zeigt alle Hütten und Restaurants im Skigebiet als Liste mit Speisekarte, Zeiten und der Angabe, wo es wegen Après-Ski laut
wird (Gregs Wunsch vom 26.12.2026). Funktioniert ohne Netz.

## Verhalten
- Berg → Übersicht → „Restaurants“ öffnet die Liste. Das Blatt einer Hütte auf der Karte führt mit „Speisekarte und Infos“ direkt zur Seite.
- Die Liste hat dieselben Hütten wie die Karte (`<id>.pois.json`). Im Skigebiet steht die nächste oben (Luftlinie), sonst nach Name.
- Suche über Name, Spezialität und Gericht. Passen Gerichte, zeigt die Karte bis zu drei davon mit Preis.
- Filter: Alle, Mit Karte (Speisekarte da), Après-Ski (lebhaft oder laut), Gemütlich. Suche, Filter und Stelle bleiben beim Zurückgehen.
- **Schnitzelindex** (seit Build 140.2, Gregs Wunsch): Preis des günstigsten Schnitzels mit Pommes auf der Karte. Er steht als Schild „Schnitzel 32 €“
  in der Liste und auf der Seite. Umschalter unter den Filtern: „Nächste zuerst“ (außerhalb „Nach Name“) oder „Schnitzelindex“ (günstigstes oben,
  bei Gleichstand nach Entfernung bzw. Name). Häuser ohne bekannten Preis stehen darunter unter „Schnitzelpreis unbekannt“.
  - Zählt: Name enthält „Schnitzel“, Pommes stehen in Name oder Hinweis. Zählt nicht: Kinderteller (Abschnitt „Kinder…“), Cordon bleu, Schnitzel mit
    anderer Beilage, Gedeck.
  - Franken werden über `menu.euro` in Euro verglichen: Sattel verlangt in Euro dieselben Zahlen (1), bei der Schmuggler-Alm gilt der EZB-Kurs vom
    24.12.2026 (1,08), dort steht „ca.“ davor und der Preis ist auf ganze Euro gerundet.
- „Webseite“ öffnet immer die deutsche Seite.
- Eine Seite zeigt: Stimmung mit Begründung, Bedienung oder Selbstbedienung, Zeiten, Saison, „Hierhin navigieren“, Speisekarte nach
  Abschnitten zum Aufklappen, Telefon, Webseite.
- **Stimmung**: „Gemütlich“, „Lebhaft“, „Laut, Après-Ski“. Sie kommt aus den Beschreibungen der Häuser und aus Reiseberichten, nicht aus einer
  Messung. Ohne Quelle steht „wissen wir nicht“, es wird nichts geraten.
- **Speisekarten**: abgelesen aus den PDFs der Betreiber (Stand 26.12.2026), 7 von 18 Häusern veröffentlichen eine. Die übrigen zeigen nur, wofür
  sie werben. „Original öffnen (PDF)“ holt die aktuelle Karte aus dem Netz. Bei jeder Karte steht, von wann sie ist
  (Silvretta-Häuser November 2026, Schmuggler-Alm Winter 2026/27, Sattel noch Winter 2024/25).
- Die Preise ändern sich nicht von selbst. Vor jeder Saison die PDFs neu ablesen und `asOf` und die Hinweise anpassen.

## Referenz-Code
- iOS: fehlt noch
- Android: `core/.../core/domain/ResortRestaurant.kt`, `app/.../features/restaurants/RestaurantsScreen.kt`,
  Daten in `android/app/src/main/assets/Resorts/ischgl/ischgl.restaurants.json` (Format in `../formats.md`)

## Plattform-Unterschiede
Keine geplant. Beim Sync die Datendatei zu den anderen nach `ios/Skitracker/Resources/Resorts/ischgl/` verschieben, Android liest sie dort mit.

## Tests
Android `ResortRestaurantTest`: jede Hütte der Karte hat einen Eintrag, Preise und Links sind plausibel, Suche, Schnitzelindex (Regeln und die sieben
Werte von Ischgl), keine englischen Seiten.
