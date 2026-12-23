#!/bin/zsh
# Erneuert die 7-Tage-Signatur der App auf Gregs iPhone von selbst (kostenlose Apple-ID in Xcode).
#
#   Tools/renew_signature.sh --install     Einrichten: Hintergrund-Dienst (alle 30 min) + Doppelklick-Datei
#   Tools/renew_signature.sh --uninstall   Dienst wieder entfernen (Sicherungen bleiben)
#   Tools/renew_signature.sh --status      Letzte Erneuerung, Ablauf, letzte Meldungen
#   Tools/renew_signature.sh --now         Sofort erneuern (über den Dienst, Ausgabe live)
#   (ohne Argument: ein Durchlauf, so ruft launchd das Skript auf)
#
# Hintergrund-Dienste dürfen nicht auf den Schreibtisch zugreifen (macOS-Datenschutz). Deshalb liegt alles
# unter ~/.skitracker-local/renew: Kopie dieses Skripts, eigener Klon von origin/main, Build und Sicherungen.
# Nach einer Änderung an diesem Skript --install noch einmal ausführen.
#
# Ablauf: iPhone erreichbar? Kein Skitag aktiv? Kein anderer Build? -> main bauen -> neue Profile holen
# -> App-Daten sichern -> drüberinstallieren (nie löschen!) -> Daten vergleichen.
set -u
setopt null_glob
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

TEAM=XPGZ64D5W3
BUNDLE_ID=com.xpgz64d5w3.skitracker.dev
UDID=00008110-000E1C4E2663A01E
LABEL=com.skitracker.renew-signature
HOME_DIR="$HOME/.skitracker-local/renew"
REPO="$HOME_DIR/repo"
DERIVED="$HOME_DIR/DerivedData"
BACKUPS="$HOME_DIR/backups"
STATE="$HOME_DIR/state"
LOG="$HOME_DIR/renew.log"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
CLICK="$HOME/Desktop/Signatur erneuern.command"
APP="$DERIVED/Build/Products/Debug-iphoneos/Skitracker.app"

NIGHT_AGE=$((20 * 3600))      # nachts (0 bis 8 Uhr) ab 20 h nach der letzten Erneuerung
DAY_AGE=$((26 * 3600))        # sonst ab 26 h
FOREIGN_WAIT=$((3 * 86400))   # so lange bleibt ein Test-Build einer anderen Sitzung unangetastet
KEEP_BACKUPS=5

say() { print -r -- "$(date '+%d.%m. %H:%M:%S') $*" >> "$LOG"; }
notify() { osascript -e "display notification \"$1\" with title \"Skitracker-Signatur\"" >/dev/null 2>&1; }
get() { [[ -f "$STATE/$1" ]] && cat "$STATE/$1" || print -r -- "${2:-}"; }
put() { print -r -- "$2" > "$STATE/$1"; }
local_time() { date -r "$1" '+%d.%m.%Y %H:%M'; }

# --- Abfragen -------------------------------------------------------------------------------------------------

profile_field() { # <mobileprovision> <key>
  security cms -D -i "$1" 2>/dev/null | plutil -extract "$2" raw -o - - 2>/dev/null
}
profile_expiry() { # <mobileprovision> -> Unixzeit, 0 bei Fehler
  local iso; iso=$(profile_field "$1" ExpirationDate)
  date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null || print 0
}
app_expiry() { # früherer Ablauf von App und Erweiterung
  local a b
  a=$(profile_expiry "$APP/embedded.mobileprovision")
  b=$(profile_expiry "$APP/PlugIns/SkitrackerWidgets.appex/embedded.mobileprovision")
  print $(( a < b ? a : b ))
}
installed_url() {
  local json; json=$(mktemp)
  xcrun devicectl device info apps --device $UDID --bundle-id $BUNDLE_ID --timeout 60 \
    --json-output "$json" >/dev/null 2>&1
  plutil -extract result.apps.0.url raw -o - "$json" 2>/dev/null
  rm -f "$json"
}
copy_from_phone() { # <Quelle> <Ziel>
  xcrun devicectl device copy from --device $UDID --domain-type appDataContainer \
    --domain-identifier $BUNDLE_ID --source "$1" --destination "$2" --timeout 600 >/dev/null 2>&1
}
# Holt nur die Datenbank und gibt "<aktive Skitage> <Skitage> <Abfahrten>" aus. Fehler, wenn sie nicht lesbar ist.
read_store() { # <Zielordner>
  local f try result
  for try in 1 2 3; do
    rm -rf "$1"; mkdir -p "$1"
    for f in Skitracker.store Skitracker.store-wal Skitracker.store-shm; do
      copy_from_phone "Library/Application Support/$f" "$1/$f"
    done
    if [[ -s "$1/Skitracker.store" && "$(sqlite3 "$1/Skitracker.store" 'pragma integrity_check' 2>/dev/null)" == ok ]]; then
      result=$(sqlite3 -separator ' ' "$1/Skitracker.store" "select
        (select count(*) from ZSKIDAYRECORD where ZISACTIVE = 1),
        (select count(*) from ZSKIDAYRECORD),
        (select count(*) from ZFUSEDRUNRECORD)" 2>/dev/null) && { print -r -- "$result"; return 0; }
    fi
    sleep 3
  done
  return 1
}
other_build_running() { pgrep -x xcodebuild >/dev/null; }

# Xcode lässt nach einem Build "ibtoold" laufen, und alle Builds teilen sich diesen Prozess. Hat ihn dieser Dienst
# gestartet, fehlt ihm der Zugriff auf den Schreibtisch, und Builds von dort scheitern mit "Operation not permitted".
# Deshalb am Ende den selbst gestarteten beenden, aber nie, während ein anderer Build ihn benutzen könnte.
end_own_ibtoold() {
  [[ -n "$ibtoold_before" ]] || return 0
  local try pid
  for try in {1..60}; do other_build_running || break; sleep 10; done
  other_build_running && { say "  ibtoold läuft weiter, ein anderer Build ist aktiv"; return 0; }
  for pid in $(pgrep -U $UID -x ibtoold); do
    [[ " $ibtoold_before " == *" $pid "* ]] || kill "$pid" 2>/dev/null
  done
  ibtoold_before=""
}

# --- Bauen und signieren --------------------------------------------------------------------------------------

build() {
  local number build
  number=$(sed -n 's/.*static let number = "\(.*\)".*/\1/p' "$REPO/ios/Skitracker/App/AppVersion.swift")
  build=$(sed -n 's/.*static let build = \([0-9]*\).*/\1/p' "$REPO/ios/Skitracker/App/AppVersion.swift")
  VERSION="$number ($build)"
  # -jobs 3 und nice: die Mac-VM stürzt unter Volllast ab.
  nice -n 10 xcodebuild build -project "$REPO/ios/Skitracker.xcodeproj" -scheme Skitracker \
    -configuration Debug -destination 'generic/platform=iOS' -allowProvisioningUpdates \
    -derivedDataPath "$DERIVED" -jobs 3 \
    CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=$TEAM \
    "PRODUCT_BUNDLE_IDENTIFIER=$BUNDLE_ID\$(BUNDLE_ID_SUFFIX)" \
    MARKETING_VERSION="$number" CURRENT_PROJECT_VERSION="$build" > "$HOME_DIR/build.log" 2>&1
}

# Legt die Profile von App und Erweiterung beiseite, damit Xcode neue mit vollen 7 Tagen holt.
renew_profiles() {
  local aside="$HOME_DIR/old-profiles" f id try
  local -a moved
  rm -rf "$aside"; mkdir -p "$aside"
  for f in "$PROFILES"/*.mobileprovision; do
    id=$(security cms -D -i "$f" 2>/dev/null | plutil -extract Entitlements xml1 -o - - 2>/dev/null \
      | grep -A1 '<key>application-identifier</key>' | sed -n 's/.*<string>\(.*\)<\/string>.*/\1/p')
    if [[ "$id" == "$TEAM.$BUNDLE_ID" || "$id" == "$TEAM.$BUNDLE_ID.Widgets" ]]; then
      mv "$f" "$aside/" && moved+=("${f:t}")
    fi
  done
  # Der erste Build danach scheitert manchmal, weil Xcode ein Profil währenddessen noch einmal ersetzt.
  for try in 1 2 3; do
    if build && codesign --verify --deep --strict "$APP" 2>/dev/null \
      && (( $(app_expiry) > $(date +%s) + 6 * 86400 )); then
      return 0
    fi
    sleep 5
  done
  for f in $moved; do cp -n "$aside/$f" "$PROFILES/" 2>/dev/null; done
  return 1
}

# --- Ein Durchlauf --------------------------------------------------------------------------------------------

fail() { # <Text>: beim nächsten Durchlauf neu versuchen, melden wenn es eng wird
  say "✗ $1"
  local left=$(( $(get expires 0) - $(date +%s) ))
  if (( manual || left < 3 * 86400 )); then notify "Nicht erneuert: $1"; fi
  return 1
}

run_once() {
  local now=$(date +%s) age hour url head before after active days runs backup new_url expires
  manual=0
  [[ -e "$STATE/now" ]] && { manual=1; rm -f "$STATE/now"; }
  age=$(( now - $(get renewed 0) )); hour=$(( 10#$(date +%H) ))
  if (( ! manual )); then
    (( age >= DAY_AGE || (age >= NIGHT_AGE && hour < 8) )) || return 0
  fi

  other_build_running && { fail "Ein anderer Xcode-Build läuft gerade."; return 1; }
  url=$(installed_url)
  if [[ -z "$url" ]]; then
    # Unterwegs ist das der Normalfall, deshalb nur bei Handstart oder knapper Frist melden.
    fail "iPhone nicht erreichbar oder App nicht installiert."; return 1
  fi

  before=$(read_store "$HOME_DIR/check") || { fail "App-Daten am iPhone nicht lesbar."; return 1; }
  read -r active days runs <<< "$before"
  (( active == 0 )) || { fail "Es läuft gerade ein Skitag."; return 1; }

  say "▶︎ Start (iPhone verbunden, $days Skitage, $runs Abfahrten)"
  git -C "$REPO" fetch -q origin main && git -C "$REPO" reset -q --hard origin/main \
    || say "  GitHub nicht erreichbar, nehme den vorhandenen Stand"
  head=$(git -C "$REPO" rev-parse --short HEAD)

  # Fremde Installation = Test-Build einer Claude-Sitzung, vielleicht neuer als main. Erst überschreiben, wenn
  # main sich seitdem bewegt hat oder nach drei Tagen.
  if [[ "$url" != "$(get url)" ]] && (( ! manual )); then
    if [[ "$url" != "$(get foreign_url)" ]]; then
      put foreign_url "$url"; put foreign_head "$head"; put foreign_since "$now"
    fi
    if [[ "$head" == "$(get foreign_head)" ]] && (( now - $(get foreign_since 0) < FOREIGN_WAIT )); then
      say "… Test-Build einer anderen Sitzung am iPhone, warte auf neuen Stand in main"; return 0
    fi
  fi

  ibtoold_before="vorher: $(pgrep -U $UID -x ibtoold | tr '\n' ' ')"
  build || { fail "Build fehlgeschlagen, siehe build.log."; return 1; }
  other_build_running && { fail "Ein anderer Xcode-Build läuft gerade."; return 1; }
  renew_profiles || { fail "Neue Signatur nicht bekommen, siehe build.log."; return 1; }
  expires=$(app_expiry)
  say "  Gebaut: $VERSION aus $head, gültig bis $(local_time $expires)"

  backup="$BACKUPS/$(date +%Y-%m-%d_%H%M%S)"; mkdir -p "$backup"
  if ! copy_from_phone "Library/Application Support" "$backup/ApplicationSupport" \
    || ! copy_from_phone "Documents" "$backup/Documents" \
    || [[ ! -s "$backup/ApplicationSupport/Skitracker.store" ]]; then
    rm -rf "$backup"; fail "Sicherung fehlgeschlagen, nichts installiert."; return 1
  fi

  # Direkt vor dem Installieren noch einmal nachsehen: das Installieren würde eine Aufzeichnung beenden.
  before=$(read_store "$HOME_DIR/check") || { fail "App-Daten am iPhone nicht lesbar."; return 1; }
  read -r active days runs <<< "$before"
  (( active == 0 )) || { fail "Es läuft gerade ein Skitag."; return 1; }
  other_build_running && { fail "Ein anderer Xcode-Build läuft gerade."; return 1; }

  xcrun devicectl device install app --device $UDID --timeout 600 "$APP" > "$HOME_DIR/install.log" 2>&1 \
    || { fail "Installation fehlgeschlagen, siehe install.log."; return 1; }
  new_url=$(installed_url)
  put renewed "$(date +%s)"; put expires "$expires"; put url "$new_url"; put version "$VERSION"

  after=$(read_store "$HOME_DIR/check") || after="nicht lesbar"
  if [[ "$after" != "$before" ]]; then
    touch "$backup/BEHALTEN"
    say "⚠️ Daten nach der Installation anders: vorher '$before', nachher '$after'. Sicherung: $backup"
    notify "Bitte Claude fragen: Daten nach dem Erneuern prüfen."
    return 1
  fi

  # Alte Sicherungen aufräumen, markierte bleiben.
  local -a all; all=("$BACKUPS"/*(/On)); local old
  for old in ${all[$((KEEP_BACKUPS + 1)),-1]}; do [[ -e "$old/BEHALTEN" ]] || rm -rf "$old"; done

  say "✓ Fertig: $VERSION installiert, $days Skitage und $runs Abfahrten da, gültig bis $(local_time $expires)"
  notify "Erneuert, gültig bis $(local_time $expires)"
}

# --- Einrichten -----------------------------------------------------------------------------------------------

install_agent() {
  mkdir -p "$STATE" "$BACKUPS" "${PLIST:h}"
  [[ -d "$REPO/.git" ]] || git clone -q https://github.com/Greg945/Skitracker.git "$REPO" || exit 1
  cp "$1" "$HOME_DIR/renew_signature.sh.new" && chmod +x "$HOME_DIR/renew_signature.sh.new" \
    && mv "$HOME_DIR/renew_signature.sh.new" "$HOME_DIR/renew_signature.sh"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$HOME_DIR/renew_signature.sh</string></array>
  <key>WorkingDirectory</key><string>$HOME_DIR</string>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>1800</integer>
  <key>StandardOutPath</key><string>$HOME_DIR/launchd.log</string>
  <key>StandardErrorPath</key><string>$HOME_DIR/launchd.log</string>
</dict></plist>
EOF
  plutil -lint "$PLIST" >/dev/null || exit 1
  print -r -- "#!/bin/zsh
exec \"$HOME_DIR/renew_signature.sh\" --now" > "$CLICK" && chmod +x "$CLICK"
  launchctl bootout gui/$UID/$LABEL 2>/dev/null; sleep 1
  launchctl bootstrap gui/$UID "$PLIST" || exit 1
  print "Eingerichtet. Protokoll: $LOG"
}

run_now() {
  local from; touch "$LOG"; from=$(( $(wc -l < "$LOG") + 1 ))
  touch "$STATE/now"
  launchctl kickstart gui/$UID/$LABEL || { print "Dienst fehlt, zuerst --install ausführen."; exit 1; }
  print "Signatur wird erneuert, das dauert ein paar Minuten …"
  while true; do
    sleep 3
    if tail -n +$from "$LOG" | grep -qE '(✓|✗|⚠️) '; then break; fi
    launchctl print gui/$UID/$LABEL 2>/dev/null | grep -q 'state = running' || [[ -e "$STATE/now" ]] || break
  done
  tail -n +$from "$LOG"
}

show_status() {
  print "Installiert: $(get version '?')"
  (( $(get renewed 0) )) && print "Erneuert:    $(local_time $(get renewed))"
  (( $(get expires 0) )) && print "Gültig bis:  $(local_time $(get expires))"
  launchctl print gui/$UID/$LABEL >/dev/null 2>&1 && print "Dienst:      läuft" || print "Dienst:      nicht eingerichtet"
  print; tail -8 "$LOG" 2>/dev/null
}

SELF="${0:A}"
manual=0
ibtoold_before=""
case "${1:-}" in
  --install) install_agent "$SELF" ;;
  --uninstall) launchctl bootout gui/$UID/$LABEL 2>/dev/null; rm -f "$PLIST" "$CLICK"; print "Dienst entfernt." ;;
  --status) show_status ;;
  --now) run_now ;;
  "") mkdir -p "$STATE" "$BACKUPS"
      run_once; end_own_ibtoold
      # Ein Handstart während des Durchlaufs wird gleich danach erledigt.
      [[ -e "$STATE/now" ]] && { run_once; end_own_ibtoold; }
      exit 0 ;;
  *) sed -n '2,8p' "$SELF"; exit 1 ;;
esac
