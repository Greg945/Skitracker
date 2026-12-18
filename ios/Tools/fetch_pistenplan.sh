#!/bin/zsh
# Lädt den offiziellen Pistenplan der Silvretta Arena (PDF von samnaun.ch) und wandelt Seite 1
# in ein JPEG für die App um (offline, zoombar).
# Urheberrecht: Bergbahnen Samnaun / Silvrettaseilbahn AG. Nur für die private Nutzung in
# dieser App. Würde die App veröffentlicht, muss das Bild raus (PLAN 4.3).
set -euo pipefail
cd "$(dirname "$0")/.."
URL="https://www.samnaun.ch/sites/samnaun/files/2026-10/Pistenplan%202026-27_web.pdf"
mkdir -p build/pistenplan
PDF=build/pistenplan/pistenplan.pdf
[[ -f $PDF ]] || curl -sSfL -A "Mozilla/5.0" -o $PDF "$URL"
OUT=Skitracker/Resources/Resorts/ischgl/ischgl.pistenplan.jpg
# QuickLook rendert das PDF scharf in der gewünschten Größe (sips nur mit 72 dpi).
qlmanage -t -s 5000 -o build/pistenplan "$PDF" >/dev/null 2>&1
sips -s format jpeg -s formatOptions 75 build/pistenplan/pistenplan.pdf.png --out "$OUT" >/dev/null
sips -g pixelWidth -g pixelHeight "$OUT"
ls -la "$OUT"
