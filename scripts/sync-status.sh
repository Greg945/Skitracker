#!/usr/bin/env bash
# Zeigt, was sich auf einer Plattform seit dem letzten Sync geändert hat.
#
#   scripts/sync-status.sh android   # Was ist auf iOS neu und fehlt noch auf Android?
#   scripts/sync-status.sh ios       # Was ist auf Android neu und fehlt noch auf iOS?
#
# Der Sync-Punkt steht in SYNC.md in einer Zeile wie:
#   <!-- sync-point ios->android: <commit> -->
set -euo pipefail
cd "$(dirname "$0")/.."

target="${1:-}"
case "$target" in
  android) source="ios" ;;
  ios)     source="android" ;;
  *) echo "Aufruf: $0 android|ios   (Zielplattform, die nachgezogen werden soll)"; exit 1 ;;
esac

if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
  echo "Hinweis: flacher Klon, hole die ganze Historie …"
  git fetch --unshallow --quiet origin || git fetch --depth=1000 --quiet origin
fi

point=$(sed -n "s/.*<!-- sync-point ${source}->${target}: *\([^ ]*\) *-->.*/\1/p" SYNC.md)
if [ -z "$point" ]; then
  echo "Kein Sync-Punkt ${source}->${target} in SYNC.md gefunden."; exit 1
fi

if [ "$point" = "none" ]; then
  echo "Noch kein Sync ${source} -> ${target}: Erster Sync = komplette Portierung."
  echo "Grundlage: docs/features/README.md (alle Funktionen mit Status) und der Code unter ${source}/."
  echo "Aktueller Stand von ${source}: $(git log -1 --format='%h %ad %s' --date=short -- "${source}/")"
  exit 0
fi

echo "Sync-Punkt ${source} -> ${target}: $(git log -1 --format='%h %ad %s' --date=short "$point")"
echo
count=$(git rev-list --count "$point"..HEAD -- "${source}/")
if [ "$count" = "0" ]; then
  echo "${target} ist auf dem Stand von ${source}. Nichts zu tun."
  exit 0
fi
echo "${count} Commit(s) unter ${source}/ seit dem Sync-Punkt (älteste zuerst):"
echo
git log --reverse --format='%h %ad %s' --date=short "$point"..HEAD -- "${source}/"
echo
echo "Geänderte Feature-Beschreibungen seit dem Sync-Punkt:"
git diff --stat "$point"..HEAD -- docs/ | sed 's/^/  /'
echo
echo "Details je Commit:  git show --stat <commit> -- ${source}/"
