#!/bin/bash
# Baut ein UNSIGNIERTES IPA für das iPhone (arm64, Release).
# Greg signiert und installiert es danach unter Windows mit Sideloadly (kostenlose Apple-ID,
# 7 Tage gültig). Bundle-ID in Sideloadly NICHT ändern, sonst sind die Daten der App weg.
#
# Aufruf (aus dem Projektordner):  Tools/build_ipa.sh
# Ergebnis:                        build/Skitracker.ipa
set -euo pipefail

cd "$(dirname "$0")/.."
BUILD_DIR="build"
ARCHIVE="$BUILD_DIR/Skitracker.xcarchive"
IPA="$BUILD_DIR/Skitracker.ipa"

rm -rf "$ARCHIVE" "$BUILD_DIR/Payload" "$IPA"
mkdir -p "$BUILD_DIR"

# Version aus Skitracker/App/AppVersion.swift (eine Quelle für App-Anzeige und Info.plist).
APP_VERSION=$(sed -n 's/.*static let number = "\(.*\)".*/\1/p' Skitracker/App/AppVersion.swift)
APP_BUILD=$(sed -n 's/.*static let build = \([0-9]*\).*/\1/p' Skitracker/App/AppVersion.swift)

echo "▶︎ Archiv bauen (ohne Signatur, Version $APP_VERSION ($APP_BUILD)) …"
# Bundle-ID fest auf Gregs ID: lokale Änderungen in Xcode (eigenes Team zum Testen am iPhone)
# dürfen nie ins IPA gelangen, sonst sind die Daten der App weg. BUNDLE_ID_SUFFIX ist nur am Widget-Ziel gesetzt
# (.Widgets), die Erweiterung braucht eine eigene ID unterhalb der App.
xcodebuild archive \
  -project Skitracker.xcodeproj \
  -scheme Skitracker \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" \
  'PRODUCT_BUNDLE_IDENTIFIER=com.greg.Skitracker$(BUNDLE_ID_SUFFIX)' \
  MARKETING_VERSION="$APP_VERSION" CURRENT_PROJECT_VERSION="$APP_BUILD" \
  -quiet

APP="$ARCHIVE/Products/Applications/Skitracker.app"
[ -d "$APP" ] || { echo "✗ App nicht im Archiv gefunden: $APP"; exit 1; }

echo "▶︎ IPA packen …"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && /usr/bin/zip -qry "Skitracker.ipa" Payload)
rm -rf "$BUILD_DIR/Payload"

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
[ "$BUNDLE_ID" = "com.greg.Skitracker" ] || { echo "✗ Falsche Bundle-ID im IPA: $BUNDLE_ID"; exit 1; }
WIDGET_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/PlugIns/SkitrackerWidgets.appex/Info.plist")
[ "$WIDGET_ID" = "com.greg.Skitracker.Widgets" ] || { echo "✗ Falsche Bundle-ID der Erweiterung: $WIDGET_ID"; exit 1; }
SIZE=$(du -h "$IPA" | cut -f1)
echo "✓ $IPA  (Version $VERSION ($BUILD), $SIZE)"
echo "  Weiter unter Windows: Sideloadly öffnen, IPA hineinziehen, Apple-ID eingeben, Start."
