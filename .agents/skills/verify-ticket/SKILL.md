---
name: verify-ticket
description: Prove a finished ticket works on the Android emulator. Drives the app by label over adb, captures a screenshot per acceptance criterion, has an independent reviewer judge the evidence, and loops failures back for fixes. Use after implementing any ticket that changes UI or behaviour, before committing or opening a PR.
argument-hint: "<ticket-id> plus its acceptance criteria"
---

# Verify ticket

Produce evidence the owner would accept instead of running the PR on the emulator themselves. Evidence comes from the same emulator they use, and a reviewer that never saw the code judges it.

Helper: `scripts/adb_ui.sh` (`dump`, `tap "<label>"`, `shot <dir> <name>`, `type "<text>"`). Labels are Flutter semantics labels, which appear as `content-desc` in the dump. Never tap by hardcoded coordinates.

## 1. Criteria

List the ticket's acceptance criteria as numbered checks. For each one, write down:

- the screen;
- the steps to reach that screen and state;
- what must be visible there.

If a criterion cannot be shown on screen (for example, a value stored internally that no screen displays), mark it `not-visual` now and name the test that covers it instead. Run that test and save its full output to `$D/NN-<check>.test.txt`. Without that file, the reviewer fails the check.

## 2. Preflight

Each shell call starts fresh, so put the `export` line at the start of every command that uses `adb`, `emulator` or `flutter` directly. `scripts/adb_ui.sh` finds adb by itself.

```sh
export PATH="$HOME/Documents/flutter/bin:$HOME/Library/Android/sdk/platform-tools:$HOME/Library/Android/sdk/emulator:$PATH"
adb devices | grep -q 'emulator-5554.*device$' || { echo "emulator-5554 not running"; exit 1; }
```

If the emulator is not running, start it with `emulator -avd Pixel_10a &` and wait until `adb shell getprop sys.boot_completed` is `1`. If it cannot start, stop and report **blocked**. A ticket must never be reported as passing without evidence.

## 3. Build, install, reset

```sh
flutter build apk --debug
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s emulator-5554 shell pm clear com.vyavahareyash.cashflow
adb -s emulator-5554 shell monkey -p com.vyavahareyash.cashflow -c android.intent.category.LAUNCHER 1
```

Load the demo data through the UI so every run starts from the same state. This path was verified on 2026-12-07.

1. Tap `Skip`. A cleared install opens with the 5-step onboarding.
2. Tap `Settings & Data Backup`.
3. If you don't see `Data, Sync & Backups`, scroll (`adb -s emulator-5554 shell input swipe 540 800 540 1800 400`) until it shows in a `dump`. Then tap it.
4. Scroll down (`... swipe 540 1800 540 800 400`) until `Populate Sample Data` shows in a `dump`. Then tap it.
5. Tap `Load Demo Data`.
6. Tap `Back` twice.
7. Check that the `Safe-to-Spend Balance` label shows a non-zero amount.

To find out whether a label is on screen before tapping, run `scripts/adb_ui.sh dump > s.xml; scripts/adb_ui.sh center "<label>" s.xml`. It exits 1 if the label is absent.

If a label has changed, find the new one in `scripts/adb_ui.sh dump` rather than guessing.

Write adb commands out in full (`adb -s emulator-5554 ...`). The shell allowlist rejects commands hidden behind variables.

## 4. Capture

`D=evidence/<ticket-id>`. Start from a clean folder (`rm -rf "$D"`).

For each check:

1. Reach the state with `tap`, `type` and swipes.
2. After each tap, confirm with `dump` that the screen you expect is showing.
3. Capture it with `scripts/adb_ui.sh shot "$D" NN-<short-check-name>`.

When a criterion depends on the theme, also capture the dark variant (the `Toggle Theme` label).

For incoming-SMS criteria, use `adb -s emulator-5554 emu sms send <sender> "<body>"`.

Write `$D/CRITERIA.md` in two parts:

1. `## Ticket criteria (verbatim)`: the ticket's acceptance criteria pasted word for word, never paraphrased.
2. `## Checks`: the numbered checks and, for each one, the file names of its evidence.

## 5. Independent review

Start a fresh subagent and give it only:

- the contents of `reviewer-prompt.md` (in this skill's folder);
- the path to `$D`.

Do not pass the diff, the implementation summary or your own opinion. It writes `$D/REPORT.md`.

## 6. Loop

If any check in `REPORT.md` is `fail`:

1. Fix the cause in the code.
2. Run the relevant tests.
3. Repeat from step 3.

Stop after 3 rounds. If checks are still failing, stop and hand them to the owner with the report.

Visual issues the reviewer lists that fall outside the ticket's criteria are not failures. Put them in the PR as follow-ups.

## 7. Report

Paste `$D/REPORT.md` into the PR body under `## Evidence`. Add the path to the local evidence folder and the commit SHA that was tested.

`evidence/` is gitignored and stays on this machine (offline-only). Never upload it anywhere.
