# Agent Evidence Loop — Design

## Intent

The owner does not trust an agent's PR until they have run it on the Android Studio emulator themselves. The loop gives them evidence from that same emulator, checked by a reviewer, so the PR can be judged without a manual run.

## Goals / non-goals

- Goal: every ticket that `implement` finishes has per-criterion screenshots from `emulator-5554`, an independent pass/fail verdict on each one, and a summary in the PR.
- Non-goal: a re-runnable regression suite (that was Approach A, which was rejected).
- Anti-goal: sending evidence to any cloud service, because the repo is offline-only.

## Approaches

- **A. A Flutter integration test per ticket on the existing marker pipeline.** Repeatable, but needs a test written for every ticket and is slower.
- **B. The agent drives the emulator over adb (chosen).** It reads the screen with `uiautomator dump`, taps by label at the centre of the element's bounds, and saves screenshots with `screencap`. No test code. The trade-off is that nothing is left to re-run.
- Web/Playwright was dropped: it is not what the owner checks, and it cannot exercise SMS.

Feasibility was checked on 2026-12-07 on Pixel_10a (API 37). Flutter exposes labels as `content-desc`, tapping by label navigates correctly, and screenshots come out at 1080x2424 and are readable by Claude.

## Design

- `scripts/adb_ui.sh`: `dump`, `tap "<label>"`, `shot <dir> <name>`, `type "<text>"`. Tap fails loudly when the label is not on screen.
- `.agents/skills/verify-ticket/SKILL.md`:
  1. install the branch;
  2. clear the app data and load the demo data through Settings;
  3. capture each criterion to `evidence/<ticket>/NN-<check>.png` plus `.xml`;
  4. a fresh reviewer subagent that sees only the criteria and the evidence returns a pass/fail verdict per criterion, plus visual issues;
  5. failures go back to the implementer, for at most 3 rounds;
  6. write `evidence/<ticket>/REPORT.md` for the PR body.
- `evidence/` is gitignored.
- `implement` calls `verify-ticket` before it commits.

## Left to the builder

- The exact reviewer prompt wording.
- Labels missing on screens, handled ticket by ticket.
- SMS injection via `adb emu sms send`, which has not been tested yet.
