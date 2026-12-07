# Cashflow Architecture & System Design

Cashflow is a local-first, privacy-focused personal finance application built with Flutter and SQLite. This document details the architectural layers, reactive state patterns, database schema, and core invariants.

---

## High-Level Architecture

Cashflow follows a clean, three-tier local architecture:

```mermaid
graph TD
    subgraph Presentation Layer
        UI[Screens & Widgets]
        AB[ListenableBuilder / AnimatedBuilder]
    end

    subgraph Domain Layer
        Models[Data Models: Account, Goal, Transaction, Category]
        Calculators[Budget, Cycle, and Pacing Logic]
    end

    subgraph Data Layer
        DBH[DatabaseHelper Singleton]
        SQL[(SQLite: cashflow.db)]
        REV[dataRevision ValueNotifier]
    end

    UI -->|Reads / Writes| DBH
    DBH -->|Executes SQL / Transactions| SQL
    DBH -->|Increments on mutation| REV
    REV -->|Notifies change| AB
    AB -->|Re-renders| UI
    DBH -->|Maps rows to| Models
    UI -->|Applies| Calculators
```

### 1. Presentation Layer (`lib/screens/`, `lib/widgets/`)
- Flutter widgets organized by feature (Dashboard, Budgets, Goals, Accounts, Analytics, Settings).
- Reactive binding via `ListenableBuilder` or `AnimatedBuilder` listening to `DatabaseHelper.dataRevision`.
- Formatting utilities (`formatCurrency`, `formatDate`) handle currency masking when Privacy Mode is active.

### 2. Domain & Model Layer (`lib/models/`)
- Immutable Dart model classes representing system entities:
  - `Account`: Bank or cash repository with running balance.
  - `Category`: Spending group with icon, color, and optional monthly spending budget.
  - `TransactionItem`: Financial event (Expense, Income, Account Transfer, Goal Lock, Goal Unlock, Goal Payment).
  - `Goal`: Savings target with deadline and status (active, completed, archived).
  - `LockedAllocation`: Virtual envelope lock binding account funds to a goal.
  - `AppSettings`: Key-value store for user preferences (payday cycle start day, privacy mode, theme).

### 3. Data & Storage Layer (`lib/database/`)
- `DatabaseHelper`: Central database manager with atomic SQLite operations.
- Platform support:
  - Mobile (Android / iOS): Native `sqflite` plugin.
  - Desktop / Tests (macOS / Linux / Windows / Unit Tests): `sqflite_common_ffi` with databaseFactory initialization.

---

## Reactive State Management (`dataRevision`)

Cashflow avoids heavy external state containers in favor of a lean, reliable event notifier ([ADR-0001](../adr/0001-reactive-state-model.md)):

```dart
class DatabaseHelper {
  // Global mutation notifier
  static final ValueNotifier<int> dataRevision = ValueNotifier<int>(0);

  static void notifyDataChanged() {
    dataRevision.value++;
  }
}
```

### How Mutation Flows
1. User creates an expense or locks funds.
2. `DatabaseHelper` wraps operations in an atomic SQLite `db.transaction(...)`.
3. Upon commit, `DatabaseHelper.notifyDataChanged()` increments `dataRevision`.
4. Any active screen listening to `DatabaseHelper.dataRevision` triggers a fresh asynchronous query.
5. All visible totals, cards, and charts refresh simultaneously with zero stale cache bugs.

---

## Database Schema & Entity Relationships

The local SQLite database schema is defined as follows:

```mermaid
erDiagram
    ACCOUNTS ||--o{ TRANSACTIONS : "source account"
    ACCOUNTS ||--o{ TRANSACTIONS : "destination account (transfers)"
    ACCOUNTS ||--o{ LOCKED_ALLOCATIONS : "holds funds for"
    GOALS ||--o{ LOCKED_ALLOCATIONS : "accumulates locks"
    CATEGORIES ||--o{ TRANSACTIONS : "classifies"

    ACCOUNTS {
        INTEGER id PK
        TEXT name
        TEXT type
        REAL balance
        TEXT created_at
        TEXT updated_at
    }

    CATEGORIES {
        INTEGER id PK
        TEXT name
        TEXT icon
        TEXT color
        REAL monthly_budget
        INTEGER is_system
    }

    TRANSACTIONS {
        INTEGER id PK
        INTEGER account_id FK
        INTEGER category_id FK
        INTEGER destination_account_id FK
        REAL amount
        TEXT type
        TEXT date
        TEXT note
        TEXT created_at
        TEXT sync_id UK "stable cross-device identity (v7)"
    }

    GOALS {
        INTEGER id PK
        TEXT name
        REAL target_amount
        TEXT target_date
        TEXT status
        TEXT created_at
    }

    LOCKED_ALLOCATIONS {
        INTEGER id PK
        INTEGER goal_id FK
        INTEGER account_id FK
        REAL amount
        TEXT created_at
    }

    APP_SETTINGS {
        TEXT key PK
        TEXT value
    }
```

Schema v7 adds `transactions.sync_id` so sync can tell a genuine new transaction from one it already has (#177). The unique index `idx_transactions_sync_id` keeps it one row per identity, and the `transactions_assign_sync_id` trigger fills a random id (`lower(hex(randomblob(16)))`) after any insert that leaves it `NULL`, so no insert path has to set it. Rows from before v7 get a deterministic `legacy:` id during migration. JSON backups and sync snapshots now carry `sync_id` on every transaction, so a backup exported from v7 can't be restored by an older app version: its restore inserts rows verbatim and fails on the unknown column. Older builds don't check `BackupCodec.schemaVersion`, so they can't refuse the file up front; restore on the same or a newer version.

### Table Definitions & Foreign Key Rules

| Table | Primary Key | Foreign Keys | On Delete Behavior |
| :--- | :--- | :--- | :--- |
| `accounts` | `id AUTOINCREMENT` | None | Restricted if linked to transactions or active locked allocations |
| `categories` | `id AUTOINCREMENT` | None | Default fallback category reassignment on delete |
| `transactions` | `id AUTOINCREMENT` | `account_id` $\to$ `accounts.id`<br>`destination_account_id` $\to$ `accounts.id`<br>`category_id` $\to$ `categories.id` | Cascades or handles balance reversal atomically |
| `goals` | `id AUTOINCREMENT` | None | `CASCADE` deletes `locked_allocations` |
| `credit_cards` | `id AUTOINCREMENT` | `account_id` $\to$ `accounts.id`<br>`default_lock_account_id` $\to$ `accounts.id` | `CASCADE` on account deletion |
| `locked_allocations`| `id AUTOINCREMENT` | `goal_id` $\to$ `goals.id`<br>`credit_card_id` $\to$ `credit_cards.id`<br>`account_id` $\to$ `accounts.id`<br>`transaction_id` $\to$ `transactions.id` | `CASCADE` on goal/card/tx deletion |
| `app_settings` | `key` | None | Simple key-value store |

---

## Core Invariants & Business Logic

### 1. Safe-to-Spend Usable Balance
Usable balance reflects cash that is not committed to any goal. See [CALCULATIONS.md](CALCULATIONS.md) and [ADR-0003](../adr/0003-tracking-only-budget-model.md).
$$\text{Usable Balance} = \max\left(\sum \text{Physical Accounts Balance} - \sum \text{Active Locked Allocations},\, 0.0\right)$$

### 2. Atomic Balance Updates
Transaction mutations must be executed inside database transactions:
- **Expense**: Deducts `amount` from `accounts.balance` where `id = account_id`. If spending on a credit card with auto-lock enabled, creates a linked locked allocation on the designated bank account tagged with `transaction_id`. That allocation reserves only the card debt not already backed by the card's existing locked allocations, capped at `amount`, so spending on a paid-off card or one holding a credit locks nothing new (#184).
- **Credit card balances**: A card's `balance` is what is owed. It may go negative, meaning the card holds a credit (for example after overpaying the bill); it is not floored at 0 (#184). Bank and cash accounts still refuse a debit that would take them below 0.
- **Income**: Adds `amount` to `accounts.balance` where `id = account_id`.
- **Account Transfer**: Simultaneously deducts from source account and credits destination account within the same SQLite transaction.
- **Transaction Deletion**: Performs exact mathematical reversal on affected accounts and removes linked allocations before deleting the row.

### 3. Virtual Envelopes (No Inter-Bank Movement)
- Locking funds toward a goal inserts a row in `locked_allocations` ([ADR-0002](../adr/0002-logical-goal-allocation.md)).
- The physical account balance in `accounts` is unaffected.
- The total locked for that goal increments, and usable balance decrements.
- Allocating more than the account's physical balance or more than the goal's remaining target is rejected.

### 4. Reverse-Then-Apply (RTA) Transaction Mutation Pattern
Every `updateTransaction` and `deleteTransaction` adheres strictly to the Reverse-Then-Apply (RTA) pattern inside a single SQLite transaction:
1. **Reverse**: Reverses the previous transaction's full balance and lock effects (restoring original physical balances and deleting/reducing associated locked allocations).
2. **Apply** (updates only): Applies the modified transaction's full balance and lock effects as a fresh transaction (including creating credit card auto-locks or goal reservations on newly selected accounts).
3. **Commit**: Updates or deletes the transaction record and broadcasts `DatabaseHelper.dataRevision`.

This eliminates incremental delta edge cases when transactions transition between accounts (e.g., Credit Card $\leftrightarrow$ Bank Account) or categories, guaranteeing stable usable balances without orphaned lock allocations or duplicate reductions.

---

## Offline Guarantees & Backup Integrity

- **Zero Cloud Dependencies**: The app operates with zero cloud backend or telemetry dependencies.
- **Atomic Import/Export**:
  - Export produces JSON or raw SQLite file.
  - Import validates schema version and required entity tables before transaction commit.
  - Restoring a backup replaces the SQLite store within a single rollback-safe operation.

---

## Offline Voice AI Architecture (ADR-0006)

Cashflow supports private, offline voice journaling using a two-stage local pipeline:

1. **Speech-to-Text (STT) Layer**:
   - Uses platform-native on-device speech recognition (`speech_to_text` wrapping Android `SpeechRecognizer` and iOS `SFSpeechRecognizer`).
   - Configured with `requiresOnDeviceRecognition: true` / `EXTRA_PREFER_OFFLINE: true` for zero cloud communication.
   - Eliminates STT weight downloads and reduces RAM footprint by ~50 MB.
   - Streaming partial transcripts update `VoicePipelineCoordinator.liveTranscriptListenable` in real-time.
2. **Small Language Model (SLM) Extraction**:
   - Uses on-device SmolLM2-360M-Instruct (Q4_K_M GGUF, ~270 MB) via `llama_cpp_dart`.
   - Constrained by a deterministic GBNF grammar to guarantee valid JSON extraction matching active accounts and categories.
   - Includes deterministic heuristic fallback if SLM is unavailable.
3. **Zero Audio Persistence (US 13)**:
   - Voice input is processed ephemerally in RAM.
   - No audio recordings or transcripts are persisted to disk or database without explicit user staging and approval.

