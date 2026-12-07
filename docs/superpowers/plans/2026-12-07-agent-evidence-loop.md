# Agent Evidence Loop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `implement` prove every ticket with screenshots from the emulator, checked by an independent reviewer subagent, and reported in the PR.

**Architecture:** A bash helper wraps adb's label-based UI driving. A `verify-ticket` skill uses the helper to capture evidence for each acceptance criterion, sends it to a fresh reviewer subagent, and loops failures back to the implementer. `implement` calls `verify-ticket` before it commits.

**Tech Stack:** bash, adb (`uiautomator`, `input`, `screencap`), Flutter 3.47.5, Claude subagents.

**Spec:** `docs/superpowers/specs/2026-12-07-agent-evidence-loop-design.md`

## Global Constraints

- Offline only. Evidence never leaves the machine, and `evidence/` is gitignored.
- Device: `emulator-5554`. Package: `com.vyavahareyash.cashflow`.
- Never tap by hardcoded coordinates. Every tap is resolved from a label in a fresh `uiautomator dump`.
- The reviewer sees only the criteria, the PNGs and the XML dumps, never the diff or the implementer's claims.
- At most 3 fix rounds, then stop and report the failures to the human.

## Review Focus

- A label that is missing from the screen must make `tap` exit non-zero with the label in the message. It must never silently tap nothing. Task 1 tests this.
- A label that appears twice: tap the last match, which is the topmost element in z-order, as in the dry run. Task 1 tests this.
- XML-escaped labels such as `Settings &amp; Data Backup` must match when given as `Settings & Data Backup`. Task 1 tests this.
- If the emulator is not running, the skill must stop with a clear message and must not report a pass. Task 2 covers this in its preflight step.
- A criterion that cannot be shown on screen, such as a calculation behind the scenes, is marked `not-visual` in the report and must never pass silently. Task 2 covers this in the reviewer contract.

---

### Task 1: `scripts/adb_ui.sh` helper

**Files:**
- Create: `scripts/adb_ui.sh`
- Test: `scripts/test_adb_ui.sh`, fixture `scripts/fixtures/ui_dump.xml` (a trimmed real dump containing `Budgets` twice and `Settings &amp; Data Backup`)

**Interfaces:**
- Produces:
  - `adb_ui.sh dump [out.xml]`: writes the current UI tree.
  - `adb_ui.sh center "<label>" <xml>`: prints `x y`, or exits 1 with `label not found: <label>`.
  - `adb_ui.sh tap "<label>"`: dumps, finds the centre and taps it.
  - `adb_ui.sh shot <dir> <name>`: writes `<dir>/<name>.png` and `<dir>/<name>.xml`.
  - `adb_ui.sh type "<text>"`: types the text with spaces escaped.
- `ADB_SERIAL` defaults to `emulator-5554`.

- [ ] **Step 1:** Write `scripts/test_adb_ui.sh` with these asserts:
  - `center "Budgets"` returns `879 1164` (the last match);
  - `center "Settings & Data Backup"` returns the centre of its bounds in the fixture;
  - `center "Nope"` exits 1 and prints `label not found: Nope`.
- [ ] **Step 2:** Run `bash scripts/test_adb_ui.sh`. Expected: FAIL, because the script doesn't exist yet.
- [ ] **Step 3:** Implement `scripts/adb_ui.sh`. Match by exact `content-desc` or `text` after unescaping `&amp;`, take the last match, and compute the centre from `bounds="[x1,y1][x2,y2]"`. Use `adb exec-out uiautomator dump /dev/tty` for the dump. `set -euo pipefail`.
- [ ] **Step 4:** Run `bash scripts/test_adb_ui.sh`. Expected: `PASS`. Then smoke-test on the device: `scripts/adb_ui.sh tap "Budgets" && scripts/adb_ui.sh shot /tmp/x budgets` produces a 1080x2424 PNG.
- [ ] **Step 5:** Commit with `feat(agents): adb label-driven UI helper`.

### Task 2: `verify-ticket` skill

**Files:**
- Create: `.agents/skills/verify-ticket/SKILL.md`, `.agents/skills/verify-ticket/reviewer-prompt.md`
- Modify: `.gitignore` (add `/evidence/`)

**Interfaces:**
- Consumes: `scripts/adb_ui.sh` from Task 1.
- Produces:
  - `evidence/<ticket>/NN-<check>.{png,xml}`;
  - `evidence/<ticket>/REPORT.md`, a table with the columns `criterion | screenshot | verdict (pass/fail/not-visual) | reason`, plus a "Visual issues" list.

- [ ] **Step 1:** Write `SKILL.md` with these steps:
  1. **Preflight:** check that `adb devices` lists `emulator-5554`. If it doesn't, stop.
  2. **Build and install:** `flutter build apk --debug && adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
  3. **Reset:** `adb shell pm clear com.vyavahareyash.cashflow`, start the app, then go to Settings & Data Backup, tap "Populate Sample Data", tap "Load Demo Data", and go back.
  4. **Capture:** for each criterion, navigate with `adb_ui.sh` and capture with `shot`.
  5. **Review:** dispatch a fresh subagent with `reviewer-prompt.md`.
  6. **On any fail:** fix, then repeat from step 2. After 3 rounds, stop.
  7. **Report:** write `REPORT.md` and paste it into the PR body.
- [ ] **Step 2:** Write `reviewer-prompt.md`. Its inputs are the criteria and the evidence folder. It gives each criterion a verdict with the reason taken from what is visible. It lists visual problems it spots, such as clipping, overlap, inconsistent number formatting and dark-mode contrast. It must use `not-visual` when a criterion can't be judged from pixels or the dump.
- [ ] **Step 3:** Add `/evidence/` to `.gitignore`. Verify: `git check-ignore evidence/x.png` prints the path.
- [ ] **Step 4:** Dry run with the made-up ticket `demo`, which has the criterion "Budgets screen shows Total Monthly Budget". Expected: `evidence/demo/01-budgets.png` and a `REPORT.md` where that criterion passes. Also expect the reviewer to flag the `₹15000` vs `₹49,000` formatting.
- [ ] **Step 5:** Commit with `feat(agents): verify-ticket evidence and visual review loop`.

### Task 3: Wire into `implement` and docs

**Files:**
- Modify: `.agents/skills/implement/SKILL.md` (before "Commit your work", add a line: run `/verify-ticket` for any change to the UI or behaviour, and include its REPORT.md in the PR)
- Modify: `AGENTS.md` Context Pointers (one line pointing to `verify-ticket`)
- Modify: `docs/engineering/DEVELOPMENT.md` (a short "Agent evidence loop" section: the emulator must be running, and evidence is written to `evidence/`)

- [ ] **Step 1:** Make the three edits.
- [ ] **Step 2:** Verify: `grep -n verify-ticket AGENTS.md .agents/skills/implement/SKILL.md docs/engineering/DEVELOPMENT.md` shows all three.
- [ ] **Step 3:** Commit with `docs(agents): require verify-ticket evidence before commit`.
