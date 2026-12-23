# App-Symbol

**Stand:** iOS ✅ seit 4.2 (Build 38) · Android ⏳ (noch ein Platzhalter)

## Was es tut
Macht die App auf dem Home-Bildschirm erkennbar: weißer Berg auf Kobaltblau, violetter Gipfel dahinter, mintgrüne Skispur.

## Verhalten
- Sticker-Stil wie die App: flache Farben aus dem Theme, dicker Rand in Tinte, kein Text.
- Dunkel und einfarbig macht iOS selbst aus dem hellen Bild.
- Gregs Wahl vom 23.12.2026 aus drei Entwürfen (Berg mit Spur, gekreuzte Ski, Skibrille).

## Referenz-Code
- iOS: `ios/Tools/make_app_icon.swift` zeichnet die Bilder in `Resources/AppIcon/`, eingetragen als `CFBundleIcons` in `Config/Info.plist`.
  Bewusst nicht im Asset-Katalog: Dort startet Xcode einen Simulator-Prozess, der auf der Entwicklungs-VM hängen bleiben kann
- Android: `app/src/main/res/drawable/ic_launcher_foreground.xml` (Platzhalter)

## Plattform-Unterschiede
iOS bekommt ein volles Quadrat (Form und Glanz macht das System). Android braucht Vorder- und Hintergrund getrennt, das Motiv muss
in der sicheren Mitte liegen.
