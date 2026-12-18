# Signatur-Ablauf (nur iOS)

**Stand:** iOS ✅ seit 1.0 · Android ➖ nicht nötig

## Was es tut
Warnt, bevor die 7-Tage-Signatur der kostenlosen Apple-ID abläuft.

## Verhalten
- Banner auf Heute ab 2 Tagen vorher, Mitteilung am Vortag 18 Uhr, Datum in Einstellungen → Info.

## Referenz-Code
- iOS: `Core/System/ProvisioningProfile.swift`, `Infrastructure/System/SignatureService.swift`

## Plattform-Unterschiede
Android-APKs laufen unbegrenzt. Nicht portieren.
