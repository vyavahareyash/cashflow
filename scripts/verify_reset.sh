#!/usr/bin/env bash
# Reset Cashflow on the emulator to the standard demo dataset, on the Home screen.
# Used by .agents/skills/verify-ticket. Exits non-zero at the first step whose label is missing.
# When the app's onboarding or settings labels change, fix this script and NAVIGATION.md together.
set -euo pipefail
cd "$(dirname "$0")"
PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools:$PATH"
SERIAL="${ADB_SERIAL:-emulator-5554}"
PKG=com.vyavahareyash.cashflow
ui=./adb_ui.sh

adb -s "$SERIAL" shell pm clear "$PKG" >/dev/null
adb -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1

$ui wait "Skip" 20 # a cleared install always opens the 5-step onboarding
$ui tap "Skip"
$ui tap "Settings"
$ui scrollto "Data, sync & backups" up
$ui tap "Data, sync & backups"
$ui scrollto "Populate sample data" down
$ui tap "Populate sample data"
$ui tap "Load demo data"
sleep 2
$ui tap "Back"
$ui tap "Back"
$ui wait "Cashflow" 10

if $ui dump | grep -q 'Safe-to-spend&#10;₹0&#10;'; then
  echo "reset failed: Safe-to-Spend is ₹0, demo data did not load" >&2
  exit 1
fi
echo "reset ok: demo data loaded"
