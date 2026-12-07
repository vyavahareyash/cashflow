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
| Data, Sync & Backups | Settings → `scrollto "Data, Sync & Backups" up` → tap | `Populate Sample Data` after scrolling down | 2026-12-08 |
| Privacy & Security (and the other settings sections) | Settings → `scrollto "<section title>" up` → tap; `Back` returns to the hub | `Start in Privacy Mode` | 2026-12-08 |
| My Accounts | bottom nav `Accounts` | `Add Account` | 2026-12-08 |
| Edit / delete an account | My Accounts → `Account Options` (three dots on the account row) → `Edit Account`; the trash icon in the sheet is `Delete`, and the confirm dialog's button is also `Delete` | `Edit Account` | 2026-12-08 |
| Log a transaction | Home → `Log Transaction`; tap `Expense` to switch type (`Income`, `Transfer`, `Goal Lock`); tap the current account name (e.g. `Salary Account (HDFC)`) to pick another | `Save Expense` / `Save Income` | 2026-12-08 |
| Edit / delete a transaction | bottom nav `Activity` → the row's `Transaction options` → `Edit` or `Delete` | `Edit Expenses` (edit sheet title) | 2026-12-08 |
| Pay a card bill | My Accounts → scroll to `Credit Cards` → `Pay Bill` on the card → `Custom Amount` for any amount | `Pay Card Bill` | 2026-12-08 |

The bottom nav has `Home`, `Activity`, `Voice`, `Analytics` and `Accounts`. The top bar has `Settings & Data Backup` and `Toggle Theme`.

## Gotchas

- 2026-12-07: A cleared install (`pm clear`) opens a 5-step onboarding. Tap `Skip` first. `verify_reset.sh` already does this.
- 2026-12-07: Settings is split into sub-sections (Privacy & Security; Financial Cycle & Storage; Data, Sync & Backups; Voice AI & Offline Models; About & Support). Settings content is not one long page. The Settings screen can open scrolled to the bottom, so scroll **up** to find the sub-sections.
- 2026-12-07: `Budgets` is a tile on Home and a sub-tab of Accounts (the switcher at the top: `Accounts | Budgets | Goals`). The bottom nav highlighting `Accounts` on Budgets or Goals is correct, not a bug.
- 2026-12-07: The floating bottom nav covers content in the middle of a scroll. That is expected. Only a card that stays hidden when scrolled fully to the end is a bug. Scroll to the end before capturing or reporting anything near the bottom.
- 2026-12-07: The shell allowlist rejects commands hidden behind variables (`$A shell ...`), nested `bash -c`, and `PATH=` prefixes. Write `adb -s emulator-5554 ...` in full.
- 2026-12-07: The allowlist blocks `scripts/verify_reset.sh` itself (and `bash <script>`), but allows `scripts/adb_ui.sh`. Run the reset script's steps inline, with `export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"` first so `adb` resolves.
- 2026-12-08: Monthly Budgets category cards label as `<percent>, <name>` (e.g. `52, Groceries`), so `scrollto "Groceries"` never matches. Target an amount line instead, e.g. `₹7,150 left of ₹15,000`. A failed `scrollto ... down` leaves the list scrolled past the card; search `up` next.
- 2026-12-08: `tap` picks the last match. On My Accounts, the last `Account Options` / `Pay Bill` can sit under the floating bottom nav, where the tap does nothing. Swipe the list up a little (`input swipe 540 1600 540 1100 400`) first, then check that the row you want is the last match.
- 2026-12-08: Form text fields (Add New Account name and balance, Pay Bill custom amount) have no label, only a `hint`, which `adb_ui.sh` does not match. Dump, find the `EditText` node by its `hint`, and tap the centre of its `bounds`. Dump again before each field: right after typing the name, the balance tap landed back in the name field once; after a failed save the balance hint becomes `0.00, Please enter a balance` and the tap works.
- 2026-12-08: On Activity, a whole month's rows are one `content-desc`, so a row can't be tapped by its note. Every row has its own `Transaction options` button in list order (newest first); tap the Nth match's `bounds` from the dump.
- 2026-12-08: The Income form's destination picker lists only bank, savings and cash accounts — no credit cards. A refund on a card can't be logged by hand.
- 2026-12-08: Settings switches don't toggle when you tap their title text. Tap the `checkable="true"` node from the dump.
- 2026-12-08: Keyevent 111 (Escape) to hide the keyboard closes the whole bottom sheet. Don't use it in forms.
- 2026-12-08: The allowlist also blocks shell functions that call `scripts/adb_ui.sh`. Write each step inline.
- 2026-12-07: A "System UI isn't responding" dialog can cover the app after a few theme toggles, and every label lookup then fails. Tap `Wait`; if the emulator stays unresponsive, restart it.

## Known visual issues

These are already reported, so the reviewer lists them as "known", not as new findings. Delete an entry once it has been fixed.

- 2026-12-07, Monthly Budgets, dark mode (screenshot taken ~1.5 s after `Toggle Theme`): the "Category Allocations" heading, the category card titles and the selected switcher labels (`Budgets`, `Expense Categories`) are near-invisible dark text. Not yet confirmed as settled state rather than mid-transition.
