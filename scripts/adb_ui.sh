#!/usr/bin/env bash
# Label-driven Android UI helper for agent evidence capture (see .agents/skills/verify-ticket).
#   adb_ui.sh dump [out.xml]          current UI tree (stdout if no file)
#   adb_ui.sh center "<label>" <xml>  print "x y" of the element, exit 1 if absent
#   adb_ui.sh tap "<label>"           dump, resolve label, tap its centre
#   adb_ui.sh shot <dir> <name>       write <dir>/<name>.png and <dir>/<name>.xml
#   adb_ui.sh type "<text>"           type into the focused field
#   adb_ui.sh wait "<label>" [secs]   poll until the label is on screen, exit 1 on timeout
#   adb_ui.sh scrollto "<label>" [down|up]  swipe until the label is on screen, exit 1 after 10 swipes
# A label matches an element's content-desc or text exactly, or one line of a multi-line label.
# When several elements match, the last one (topmost in draw order) wins.
set -euo pipefail
# Each agent shell starts fresh, so find adb without relying on an earlier PATH export.
PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools:$PATH"
SERIAL="${ADB_SERIAL:-emulator-5554}"
adb_() { adb -s "$SERIAL" "$@"; }

dump() {
  local xml
  xml=$(adb_ exec-out uiautomator dump /dev/tty | sed 's/UI hierchary dumped to.*//')
  if [ -n "${1:-}" ]; then printf '%s\n' "$xml" > "$1"; else printf '%s\n' "$xml"; fi
}

center() {
  local label="$1" xml="$2" xy
  if [ -z "$label" ]; then echo "label not found: (empty label)" >&2; return 1; fi
  xy=$(LABEL="$label" awk 'BEGIN { RS = "<node"; want = ENVIRON["LABEL"] }
    function unesc(s) {
      gsub(/&#10;/, "\n", s); gsub(/&quot;/, "\"", s); gsub(/&apos;/, "\047", s)
      gsub(/&lt;/, "<", s); gsub(/&gt;/, ">", s); gsub(/&amp;/, "\\&", s); return s
    }
    function attr(name,   m) {
      if (match($0, name "=\"[^\"]*\"")) { m = substr($0, RSTART, RLENGTH); return substr(m, length(name) + 3, length(m) - length(name) - 3) }
      return ""
    }
    function hit(v,   n, parts, i) {
      if (v == want) return 1
      n = split(v, parts, "\n"); for (i = 1; i <= n; i++) if (parts[i] == want) return 1
      return 0
    }
    NR > 1 {
      if (hit(unesc(attr("content-desc"))) || hit(unesc(attr("text")))) {
        split(attr("bounds"), b, /[^0-9]+/)
        res = int((b[2] + b[4]) / 2) " " int((b[3] + b[5]) / 2)
      }
    }
    END { if (res != "") print res }' "$xml")
  if [ -z "$xy" ]; then echo "label not found: $label" >&2; return 1; fi
  echo "$xy"
}

tap() {
  local tmp xy
  tmp=$(mktemp)
  dump "$tmp"
  xy=$(center "$1" "$tmp") || { rm -f "$tmp"; exit 1; }
  rm -f "$tmp"
  # shellcheck disable=SC2086
  adb_ shell input tap $xy
  sleep "${ADB_UI_SETTLE:-1.5}"
}

# Poll the screen until the label shows, optionally swiping between polls (up = reveal content above).
find_() {
  local label="$1" swipe="$2" tries="${3:-10}" tmp i
  tmp=$(mktemp)
  for ((i = 0; i < tries; i++)); do
    dump "$tmp"
    if center "$label" "$tmp" >/dev/null 2>&1; then rm -f "$tmp"; return 0; fi
    case "$swipe" in
      down) adb_ shell input swipe 540 1800 540 800 400 ;;
      up) adb_ shell input swipe 540 800 540 1800 400 ;;
    esac
    sleep 1
  done
  rm -f "$tmp"
  echo "label not found after $tries tries: $label" >&2
  return 1
}

shot() {
  mkdir -p "$1"
  adb_ exec-out screencap -p > "$1/$2.png"
  dump "$1/$2.xml"
}

# `input text` runs through the device shell: backslash every non-alphanumeric, then spaces become %s.
esc() { printf '%s' "$1" | sed -e 's/[^A-Za-z0-9 ]/\\&/g' -e 's/ /%s/g'; }
type_() { adb_ shell input text "$(esc "$1")"; }

cmd="${1:-}"; shift || true
case "$cmd" in
  dump) dump "${1:-}" ;;
  center) center "$1" "$2" ;;
  tap) tap "$1" ;;
  shot) shot "$1" "$2" ;;
  type) type_ "$1" ;;
  esc) esc "$1" ;;
  wait) find_ "$1" none "${2:-15}" ;;
  scrollto) find_ "$1" "${2:-down}" ;;
  *) sed -n '2,11p' "$0"; exit 2 ;;
esac
