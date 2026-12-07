---
name: verify-ticket
description: Prove a finished ticket works on the Android emulator. Drives the app by label over adb, captures a screenshot per acceptance criterion, has an independent reviewer judge the evidence, and loops failures back for fixes. Use after implementing any ticket that changes UI or behaviour, before committing or opening a PR.
argument-hint: "<ticket-id> plus its acceptance criteria"
---

# Verify ticket

Produce evidence the owner would accept instead of running the PR on the emulator themselves. Evidence comes from the same emulator they use, and a reviewer that never saw the code judges it.

Helpers:

- `scripts/adb_ui.sh`: `dump`, `tap "<label>"`, `wait "<label>"`, `scrollto "<label>" [down|up]`, `shot <dir> <name>`, `type "<text>"`.
- `scripts/verify_reset.sh`: resets the app to demo data, on the Home screen.

Read `NAVIGATION.md` (in this skill's folder) before navigating. It has the known paths to each screen, the gotchas, and the visual issues already reported.

Labels are Flutter semantics labels, which appear as `content-desc` in the dump. Never tap by hardcoded coordinates.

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
scripts/verify_reset.sh
```

`verify_reset.sh` clears the app data, skips onboarding, loads the demo data through Settings, and checks that Safe-to-Spend is non-zero. It takes about a minute.

If the script fails, the UI has changed:

1. Find the new labels with `scripts/adb_ui.sh dump`.
2. Fix the script and `NAVIGATION.md` in this same branch.
3. Run the script again.

Never skip the reset.

Write adb commands out in full (`adb -s emulator-5554 ...`). The shell allowlist rejects commands hidden behind variables.

## 4. Capture

`D=evidence/<ticket-id>`. Start from a clean folder (`rm -rf "$D"`).

For each check:

1. Reach the state using the paths in `NAVIGATION.md`, with `tap`, `scrollto` and `type`.
2. After each tap, run `wait "<ready label>"` to confirm that the screen you expect is showing.
3. Capture it with `scripts/adb_ui.sh shot "$D" NN-<short-check-name>`.

When a criterion depends on the theme, also capture the dark variant (the `Toggle Theme` label).

For incoming-SMS criteria, use `adb -s emulator-5554 emu sms send <sender> "<body>"`.

Write `$D/CRITERIA.md` in two parts:

1. `## Ticket criteria (verbatim)`: the ticket's acceptance criteria pasted word for word, never paraphrased.
2. `## Checks`: the numbered checks and, for each one, the file names of its evidence.

## 5. Independent review

Start a fresh subagent on the most capable model available (in Claude Code, `model: opus`). Do not use a smaller model to save cost: this step is the quality gate. Give it only:

- the contents of `reviewer-prompt.md` (in this skill's folder);
- the path to `$D`;
- the path to `NAVIGATION.md`, so it can mark known visual issues as known.

Do not pass the diff, the implementation summary or your own opinion.

The reviewer replies with the report. Save its reply word for word to `$D/REPORT.md`, without editing it.

## 6. Loop

If any check in `REPORT.md` is `fail`:

1. Fix the cause in the code.
2. Run the relevant tests.
3. Repeat from step 3.

Stop after 3 rounds. If checks are still failing, stop and hand them to the owner with the report.

Visual issues the reviewer lists that fall outside the ticket's criteria are not failures. Put them in the PR as follow-ups.

## 7. Report

Paste `$D/REPORT.md` into the PR body under `## Evidence`. Add the path to the local evidence folder and the commit SHA that was tested.

`evidence/` is gitignored and never committed or uploaded. The reviewer reads the screenshots through the model, which is why every run uses demo data and never real finances.

## 8. Record what you learned

Before you finish, update `NAVIGATION.md` in the same branch. Its changes then show up in the PR diff. Record a change only if this run showed it on the device:

- **A path changed, or you found a new one:** fix or add its row in the screen map, with today's date.
- **Something cost you a retry:** add a gotcha. Examples: a label that wasn't where you expected, an extra scroll, a dialog that got in the way.
- **A known visual issue is now fixed:** delete its entry.
- **The reviewer found a new visual issue outside the ticket:** add it under "Known visual issues".
- **An entry turned out wrong:** correct it or delete it. Do not append a contradiction below it.

If nothing new happened, leave the file alone.
