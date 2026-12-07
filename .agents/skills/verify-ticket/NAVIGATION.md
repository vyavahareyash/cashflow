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
| Monthly Budgets | tap `Budgets` (tile on Home) | `Total Monthly Budget` | 2026-12-07 |
| Settings & Data | tap `Settings & Data Backup` (gear, top right) | `Settings & Data` | 2026-12-07 |
| Data, Sync & Backups | Settings → `scrollto "Data, Sync & Backups" up` → tap | `Populate Sample Data` after scrolling down | 2026-12-07 |

The bottom nav has `Home`, `Activity`, `Voice`, `Analytics` and `Accounts`. The top bar has `Settings & Data Backup` and `Toggle Theme`.

## Gotchas

- 2026-12-07: A cleared install (`pm clear`) opens a 5-step onboarding. Tap `Skip` first. `verify_reset.sh` already does this.
- 2026-12-07: Settings is split into sub-sections (Privacy & Security; Financial Cycle & Storage; Data, Sync & Backups; Voice AI & Offline Models; About & Support). Settings content is not one long page. The Settings screen can open scrolled to the bottom, so scroll **up** to find the sub-sections.
- 2026-12-07: `Budgets` is a tile on Home, not a bottom-nav tab.
- 2026-12-07: The floating bottom nav covers the lowest card on long lists. Scroll before capturing anything near the bottom.
- 2026-12-07: The shell allowlist rejects commands hidden behind variables (`$A shell ...`), nested `bash -c`, and `PATH=` prefixes. Write `adb -s emulator-5554 ...` in full.

## Known visual issues

These are already reported, so the reviewer lists them as "known", not as new findings. Delete an entry once it has been fixed.

- 2026-12-07, Monthly Budgets: category amounts have no thousands separator (`₹15000 left of ₹15000`), while the summary card uses one (`₹49,000`).
- 2026-12-07, Monthly Budgets: the bottom nav highlights `Accounts`.
- 2026-12-07, Monthly Budgets: the floating bottom nav covers the third category card (Shopping), leaving only its progress bar and a clipped "100%" visible.
- 2026-12-07, Monthly Budgets: the "Budgeted" chip shows the amount spent so far, not the sum of the category limits. The intended meaning is unconfirmed.
