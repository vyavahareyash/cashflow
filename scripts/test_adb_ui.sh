#!/usr/bin/env bash
# Offline self-check for adb_ui.sh label resolution (no device needed).
set -uo pipefail
cd "$(dirname "$0")"
X=fixtures/ui_dump.xml
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3' got '$2'"; fail=1; fi; }

check "last match wins"        "$(./adb_ui.sh center 'Budgets' "$X")" "879 1164"
check "xml-escaped label"      "$(./adb_ui.sh center 'Settings & Data Backup' "$X")" "880 216"
check "matches text attribute" "$(./adb_ui.sh center 'Amount' "$X")" "20 30"
check "matches one line of a multi-line label" "$(./adb_ui.sh center '18 days left' "$X")" "200 300"
out=$(./adb_ui.sh center 'Nope' "$X" 2>&1); rc=$?
check "missing label exits 1"  "$rc" "1"
check "missing label message"  "$out" "label not found: Nope"
./adb_ui.sh center '' "$X" >/dev/null 2>&1; rc=$?
check "empty label exits 1"    "$rc" "1"
check "escapes shell chars for input text" "$(./adb_ui.sh esc "Rent & Tom's \$(x);")" 'Rent%s\&%sTom\'"'"'s%s\$\(x\)\;'

if [ "$fail" = 0 ]; then echo PASS; else echo FAILED; exit 1; fi
