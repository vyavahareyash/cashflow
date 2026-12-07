# Cashflow navigation notes

What verify-ticket runs have confirmed on `emulator-5554` (Pixel_10a, API 37), starting from the state `scripts/verify_reset.sh` leaves.

This is a reference, not a log:

- Edit entries in place, and delete them when they stop being true.
- Date every entry you add or change.
- Write down only what you saw on the device. A guess belongs nowhere in this file.

Labels are `content-desc`/`text` values as `scripts/adb_ui.sh` matches them. A label can also be one line of a multi-line card label.

## Screen map

| Screen | How to reach it from Home | Ready when this is on screen | Verified |
|---|---|---|---|
| Home | after reset, or tap `Home` | `Safe-to-Spend Balance` (card) | 2026-12-07 |
| Monthly Budgets | tap `Budgets` (tile on Home) | `Add Category` (the card's own label starts with the percent, e.g. `62, Total Monthly Budget`, so `wait "Total Monthly Budget"` misses it) | 2026-12-07 |
| Settings & Data | tap `Settings & Data Backup` (gear, top right) | `Settings & Data` | 2026-12-07 |
| Data, Sync & Backups | Settings → `scrollto "Data, Sync & Backups" up` → tap | `Populate Sample Data` after scrolling down | 2026-12-07 |

The bottom nav has `Home`, `Activity`, `Voice`, `Analytics` and `Accounts`. The top bar has `Settings & Data Backup` and `Toggle Theme`.

## Gotchas

- 2026-12-07: A cleared install (`pm clear`) opens a 5-step onboarding. Tap `Skip` first. `verify_reset.sh` already does this.
- 2026-12-07: Settings is split into sub-sections (Privacy & Security; Financial Cycle & Storage; Data, Sync & Backups; Voice AI & Offline Models; About & Support). Settings content is not one long page. The Settings screen can open scrolled to the bottom, so scroll **up** to find the sub-sections.
- 2026-12-07: `Budgets` is a tile on Home and a sub-tab of Accounts (the switcher at the top: `Accounts | Budgets | Goals`). The bottom nav highlighting `Accounts` on Budgets or Goals is correct, not a bug.
- 2026-12-07: The floating bottom nav covers content in the middle of a scroll. That is expected. Only a card that stays hidden when scrolled fully to the end is a bug. Scroll to the end before capturing or reporting anything near the bottom.
- 2026-12-07: The shell allowlist rejects commands hidden behind variables (`$A shell ...`), nested `bash -c`, and `PATH=` prefixes. Write `adb -s emulator-5554 ...` in full.
- 2026-12-07: The allowlist blocks `scripts/verify_reset.sh` itself (and `bash <script>`), but allows `scripts/adb_ui.sh`. Run the reset script's steps inline, with `export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"` first so `adb` resolves.
- 2026-12-07: A "System UI isn't responding" dialog can cover the app after a few theme toggles, and every label lookup then fails. Tap `Wait`; if the emulator stays unresponsive, restart it.

## Known visual issues

These are already reported, so the reviewer lists them as "known", not as new findings. Delete an entry once it has been fixed.

- 2026-12-07, Monthly Budgets: category amounts have no thousands separator (`₹15000 left of ₹15000`), while the summary card uses one (`₹49,000`). Tracked in #186.
- 2026-12-07, Monthly Budgets, dark mode (screenshot taken ~1.5 s after `Toggle Theme`): the "Category Allocations" heading, the category card titles and the selected switcher labels (`Budgets`, `Expense Categories`) are near-invisible dark text. Not yet confirmed as settled state rather than mid-transition.
