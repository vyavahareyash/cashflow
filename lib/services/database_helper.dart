import 'dart:convert' show jsonEncode, utf8;
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:cashflow/services/database_io_helper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cashflow/services/backup_platform.dart';
import 'package:cashflow/services/backup_codec.dart';

import 'package:cashflow/models/account_model.dart';
import 'package:cashflow/models/category_model.dart';
import 'package:cashflow/models/transaction_model.dart';
import 'package:cashflow/models/goal_model.dart';
import 'package:cashflow/models/credit_card_model.dart';
import 'package:cashflow/models/locked_allocation_model.dart';
import 'package:cashflow/models/salary_cycle.dart';
import 'package:cashflow/models/draft_transaction.dart';
import 'package:cashflow/models/tracked_sms_message.dart';

class DatabaseHelper {
  static String _dbName = 'money_tracker.db';
  static void setTestDatabaseName(String name) {
    _dbName = name;
  }

  // Singleton pattern: ensures only one database connection exists
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static Future<Database>? _databaseFuture;

  /// Global notifier that broadcasts whenever any financial data or database state changes
  static final ValueNotifier<int> dataRevision = ValueNotifier<int>(0);

  /// Notifier that broadcasts whether the app is running in walkthrough demo mode
  static final ValueNotifier<bool> walkthroughDemoModeNotifier =
      ValueNotifier<bool>(false);

  bool _isWalkthroughDemoMode = false;
  bool get isWalkthroughDemoMode => _isWalkthroughDemoMode;
  String? _walkthroughSnapshot;
  String? lastImportError;

  static bool _suppressNotifications = false;

  static void notifyDataChanged() {
    if (_suppressNotifications) return;
    dataRevision.value++;
  }

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;
    _databaseFuture ??= _initDB(_dbName);
    _database = await _databaseFuture;
    return _database!;
  }

  Future<void> clearAllTables() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('locked_allocations');
      await txn.delete('transactions');
      await txn.delete('goals');
      await txn.delete('credit_cards');
      await txn.delete('categories');
      await txn.delete('accounts');
      await txn.execute(
        'CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
      await txn.delete('app_settings');
    });
    notifyDataChanged();
  }

  Future<void> resetDatabase() async {
    if (kIsWeb) {
      await clearAllTables();
      return;
    }

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _dbName);
    await deleteDatabase(path);
    _database = null; // Reset the singleton instance
    _databaseFuture = null;
    notifyDataChanged();
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = filePath == inMemoryDatabasePath
        ? inMemoryDatabasePath
        : join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 7,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onOpen: (db) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS app_settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await _consolidateDuplicateGoalAllocations(db);
      },
      onCreate: _createDB,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _migrateV1toV2(db);
        }
        if (oldVersion < 3) {
          await _migrateV2toV3(db);
        }
        if (oldVersion < 4) {
          await _migrateV3toV4(db);
        }
        if (oldVersion < 5) {
          await _migrateV4toV5(db);
        }
        if (oldVersion < 6) {
          await _migrateV5toV6(db);
        }
        if (oldVersion < 7) {
          await _migrateV6toV7(db);
        }
      },
    );
  }

  Future<void> _migrateV1toV2(Database db) async {
    final goalsExists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'goals'",
    );
    if (goalsExists.isEmpty) {
      await db.execute('''
        CREATE TABLE goals (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          total_target REAL NOT NULL,
          target_date TEXT NOT NULL,
          current_saved REAL NOT NULL
        )
      ''');
    }

    final legacyTransactions = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
    );

    if (legacyTransactions.isNotEmpty) {
      await db.execute('''
        CREATE TABLE transactions_migration (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER NOT NULL,
          destination_account_id INTEGER DEFAULT NULL,
          category_id INTEGER DEFAULT NULL,
          goal_id INTEGER DEFAULT NULL,
          amount REAL NOT NULL,
          date TEXT NOT NULL,
          note TEXT,
          type TEXT DEFAULT 'expense'
        )
      ''');
      await db.execute('''
        INSERT INTO transactions_migration (
          id,
          account_id,
          destination_account_id,
          category_id,
          goal_id,
          amount,
          date,
          note,
          type
        )
        SELECT
          id,
          account_id,
          NULL,
          category_id,
          NULL,
          amount,
          date,
          note,
          'expense'
        FROM transactions
      ''');
      await db.execute('DROP TABLE transactions');
    }

    final legacyCategories = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'categories'",
    );

    if (legacyCategories.isNotEmpty) {
      await db.execute('''
        CREATE TABLE categories_new (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          monthly_budget REAL DEFAULT NULL
        )
      ''');
      await db.execute('''
        INSERT INTO categories_new (id, name, monthly_budget)
        SELECT id, name, monthly_budget
        FROM categories
      ''');
      await db.execute('DROP TABLE categories');
      await db.execute('ALTER TABLE categories_new RENAME TO categories');
    }

    if (legacyTransactions.isNotEmpty) {
      await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER NOT NULL,
          destination_account_id INTEGER DEFAULT NULL,
          category_id INTEGER DEFAULT NULL,
          goal_id INTEGER DEFAULT NULL,
          amount REAL NOT NULL,
          date TEXT NOT NULL,
          note TEXT,
          type TEXT NOT NULL DEFAULT 'expense'
            CHECK (type IN ('expense', 'income', 'transfer', 'goal_lock', 'goal_unlock', 'goal_payment')),
          FOREIGN KEY (account_id) REFERENCES accounts (id),
          FOREIGN KEY (destination_account_id) REFERENCES accounts (id),
          FOREIGN KEY (category_id) REFERENCES categories (id),
          FOREIGN KEY (goal_id) REFERENCES goals (id)
        )
      ''');
      await db.execute('''
        INSERT INTO transactions (
          id,
          account_id,
          destination_account_id,
          category_id,
          goal_id,
          amount,
          date,
          note,
          type
        )
        SELECT
          id,
          account_id,
          destination_account_id,
          category_id,
          goal_id,
          amount,
          date,
          note,
          type
        FROM transactions_migration
      ''');
      await db.execute('DROP TABLE transactions_migration');
    }
  }

  Future<void> _migrateV2toV3(Database db) async {
    final ccExists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'credit_cards'",
    );
    if (ccExists.isEmpty) {
      await db.execute('''
        CREATE TABLE credit_cards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          account_id INTEGER NOT NULL UNIQUE,
          credit_limit REAL NOT NULL,
          statement_day INTEGER NOT NULL DEFAULT 1,
          due_day INTEGER NOT NULL DEFAULT 20,
          default_lock_account_id INTEGER,
          auto_lock INTEGER NOT NULL DEFAULT 1,
          FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE CASCADE,
          FOREIGN KEY (default_lock_account_id) REFERENCES accounts (id)
        )
      ''');
    }

    final lockTableExists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'locked_allocations'",
    );
    if (lockTableExists.isEmpty) {
      await db.execute('''
        CREATE TABLE locked_allocations (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          goal_id INTEGER DEFAULT NULL,
          credit_card_id INTEGER DEFAULT NULL,
          account_id INTEGER NOT NULL,
          amount REAL NOT NULL,
          FOREIGN KEY (goal_id) REFERENCES goals (id),
          FOREIGN KEY (credit_card_id) REFERENCES credit_cards (id) ON DELETE CASCADE,
          FOREIGN KEY (account_id) REFERENCES accounts (id)
        )
      ''');
    } else {
      final lockCols = await db.rawQuery(
        "PRAGMA table_info('locked_allocations')",
      );
      final hasCreditCardId = lockCols.any(
        (c) => c['name'] == 'credit_card_id',
      );
      if (!hasCreditCardId) {
        await db.execute('''
          CREATE TABLE locked_allocations_v3 (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            goal_id INTEGER DEFAULT NULL,
            credit_card_id INTEGER DEFAULT NULL,
            account_id INTEGER NOT NULL,
            amount REAL NOT NULL,
            FOREIGN KEY (goal_id) REFERENCES goals (id),
            FOREIGN KEY (credit_card_id) REFERENCES credit_cards (id) ON DELETE CASCADE,
            FOREIGN KEY (account_id) REFERENCES accounts (id)
          )
        ''');
        await db.execute('''
          INSERT INTO locked_allocations_v3 (id, goal_id, credit_card_id, account_id, amount)
          SELECT id, goal_id, NULL, account_id, amount FROM locked_allocations
        ''');
        await db.execute('DROP TABLE locked_allocations');
        await db.execute(
          'ALTER TABLE locked_allocations_v3 RENAME TO locked_allocations',
        );
      }
    }

    final txSql = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
    );
    if (txSql.isNotEmpty) {
      final sql = (txSql.first['sql'] as String? ?? '').toLowerCase();
      if (!sql.contains('cc_payment')) {
        await db.execute('''
          CREATE TABLE transactions_v3 (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            account_id INTEGER NOT NULL,
            destination_account_id INTEGER DEFAULT NULL,
            category_id INTEGER DEFAULT NULL,
            goal_id INTEGER DEFAULT NULL,
            amount REAL NOT NULL,
            date TEXT NOT NULL,
            note TEXT,
            type TEXT NOT NULL DEFAULT 'expense'
              CHECK (type IN ('expense', 'income', 'transfer', 'goal_lock', 'goal_unlock', 'goal_payment', 'cc_payment', 'cc_lock', 'cc_unlock')),
            FOREIGN KEY (account_id) REFERENCES accounts (id),
            FOREIGN KEY (destination_account_id) REFERENCES accounts (id),
            FOREIGN KEY (category_id) REFERENCES categories (id),
            FOREIGN KEY (goal_id) REFERENCES goals (id)
          )
        ''');
        await db.execute('''
          INSERT INTO transactions_v3 (id, account_id, destination_account_id, category_id, goal_id, amount, date, note, type)
          SELECT id, account_id, destination_account_id, category_id, goal_id, amount, date, note, type FROM transactions
        ''');
        await db.execute('DROP TABLE transactions');
        await db.execute('ALTER TABLE transactions_v3 RENAME TO transactions');
      }
    }
  }

  Future<void> _migrateV3toV4(Database db) async {
    final catCols = await db.rawQuery("PRAGMA table_info('categories')");
    final hasType = catCols.any((c) => c['name'] == 'type');
    if (!hasType) {
      await db.execute(
        "ALTER TABLE categories ADD COLUMN type TEXT NOT NULL DEFAULT 'expense'",
      );
    }

    final incomeCats = await db.rawQuery(
      "SELECT id FROM categories WHERE type = 'income'",
    );
    if (incomeCats.isEmpty) {
      final defaultIncome = [
        'Salary',
        'Freelance',
        'Investments',
        'Rental',
        'Gifts',
        'Other Income',
      ];
      for (final name in defaultIncome) {
        await db.insert('categories', {
          'name': name,
          'monthly_budget': null,
          'type': 'income',
        });
      }
    }
  }

  Future<void> _migrateV4toV5(Database db) async {
    // 1. Add account_number_suffix to accounts table if not present
    final accCols = await db.rawQuery("PRAGMA table_info('accounts')");
    final hasSuffix = accCols.any((c) => c['name'] == 'account_number_suffix');
    if (!hasSuffix) {
      await db.execute(
        'ALTER TABLE accounts ADD COLUMN account_number_suffix TEXT',
      );
    }

    // 2. Create tracked_sms_messages table if not exists
    final smsTable = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tracked_sms_messages'",
    );
    if (smsTable.isEmpty) {
      await db.execute('''
        CREATE TABLE tracked_sms_messages (
          id TEXT PRIMARY KEY,
          sender TEXT NOT NULL,
          raw_body TEXT NOT NULL,
          received_at TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'pending',
          draft_json TEXT,
          account_suffix TEXT,
          merchant TEXT
        )
      ''');
    }
  }

  Future<void> _migrateV5toV6(Database db) async {
    final lockTableExists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'locked_allocations'",
    );
    if (lockTableExists.isEmpty) return;

    final lockCols = await db.rawQuery(
      "PRAGMA table_info('locked_allocations')",
    );
    final hasTxId = lockCols.any((c) => c['name'] == 'transaction_id');
    if (!hasTxId) {
      await db.execute(
        'ALTER TABLE locked_allocations ADD COLUMN transaction_id INTEGER REFERENCES transactions(id) ON DELETE CASCADE',
      );
    }
  }

  /// Gives every transaction a stable `sync_id` so sync can tell genuine
  /// same-day duplicates apart (#177). Idempotent; also runs on fresh install.
  Future<void> _migrateV6toV7(Database db) async {
    final cols = await db.rawQuery("PRAGMA table_info('transactions')");
    if (cols.isEmpty) return;
    if (!cols.any((c) => c['name'] == 'sync_id')) {
      await db.execute('ALTER TABLE transactions ADD COLUMN sync_id TEXT');
    }
    final rows = (await db.query(
      'transactions',
      where: 'sync_id IS NULL',
      orderBy: 'id',
    )).map(Map<String, dynamic>.from).toList();
    fillLegacySyncIds(rows);
    for (final row in rows) {
      await db.update(
        'transactions',
        {'sync_id': row['sync_id']},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_transactions_sync_id ON transactions (sync_id)',
    );
    // Every insert path gets an identity without each call site knowing.
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS transactions_assign_sync_id
      AFTER INSERT ON transactions WHEN NEW.sync_id IS NULL
      BEGIN
        UPDATE transactions SET sync_id = lower(hex(randomblob(16)))
        WHERE id = NEW.id;
      END
    ''');
  }

  /// Assigns a deterministic `sync_id` to rows that lack one (pre-#177 data),
  /// so the same legacy history gets the same identity on every device.
  /// Identical rows are told apart by their order in [rows].
  static void fillLegacySyncIds(List<Map<String, dynamic>> rows) {
    final seen = <String, int>{};
    for (final row in rows) {
      if (row['sync_id'] != null) continue;
      final key =
          '${row['date']}|${(row['amount'] as num).toDouble()}|${row['type'] ?? 'expense'}|${row['note'] ?? ''}';
      final n = seen[key] = (seen[key] ?? -1) + 1;
      row['sync_id'] = 'legacy:$key#$n';
    }
  }

  // --- CREATE TABLES ---
  Future _createDB(Database db, int version) async {
    // 1. Accounts Table
    await db.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        balance REAL NOT NULL,
        type TEXT NOT NULL,
        account_number_suffix TEXT
      )
    ''');

    // 2. Categories Table
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        monthly_budget REAL DEFAULT NULL,
        type TEXT NOT NULL DEFAULT 'expense'
      )
    ''');

    // 3. Transactions Table
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        destination_account_id INTEGER DEFAULT NULL,
        category_id INTEGER DEFAULT NULL,
        goal_id INTEGER DEFAULT NULL,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT,
        type TEXT NOT NULL DEFAULT 'expense'
          CHECK (type IN ('expense', 'income', 'transfer', 'goal_lock', 'goal_unlock', 'goal_payment', 'cc_payment', 'cc_lock', 'cc_unlock')),
        sync_id TEXT,
        FOREIGN KEY (account_id) REFERENCES accounts (id),
        FOREIGN KEY (destination_account_id) REFERENCES accounts (id),
        FOREIGN KEY (category_id) REFERENCES categories (id),
        FOREIGN KEY (goal_id) REFERENCES goals (id)
      )
    ''');
    await _migrateV6toV7(db);

    // 4. Goals Table
    await db.execute('''
      CREATE TABLE goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        total_target REAL NOT NULL,
        target_date TEXT NOT NULL,
        current_saved REAL NOT NULL
      )
    ''');

    // 5. Credit Cards Table
    await db.execute('''
      CREATE TABLE credit_cards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL UNIQUE,
        credit_limit REAL NOT NULL,
        statement_day INTEGER NOT NULL DEFAULT 1,
        due_day INTEGER NOT NULL DEFAULT 20,
        default_lock_account_id INTEGER,
        auto_lock INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE CASCADE,
        FOREIGN KEY (default_lock_account_id) REFERENCES accounts (id)
      )
    ''');

    // 6. Locked Allocations Table (The Bridge)
    await db.execute('''
      CREATE TABLE locked_allocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        goal_id INTEGER DEFAULT NULL,
        credit_card_id INTEGER DEFAULT NULL,
        account_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        transaction_id INTEGER DEFAULT NULL,
        FOREIGN KEY (goal_id) REFERENCES goals (id),
        FOREIGN KEY (credit_card_id) REFERENCES credit_cards (id) ON DELETE CASCADE,
        FOREIGN KEY (account_id) REFERENCES accounts (id),
        FOREIGN KEY (transaction_id) REFERENCES transactions (id) ON DELETE CASCADE
      )
    ''');

    // 7. App Settings Table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    // 8. Tracked SMS Messages Table
    await db.execute('''
      CREATE TABLE tracked_sms_messages (
        id TEXT PRIMARY KEY,
        sender TEXT NOT NULL,
        raw_body TEXT NOT NULL,
        received_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        draft_json TEXT,
        account_suffix TEXT,
        merchant TEXT
      )
    ''');
  }

  // --- ACCOUNT OPERATIONS ---
  Future<int> createAccount(Account account) async {
    final db = await instance.database;
    final id = await db.insert('accounts', account.toMap());
    notifyDataChanged();
    return id;
  }

  Future<List<Account>> readAllAccounts() async {
    final db = await instance.database;
    final result = await db.query('accounts');
    return result.map(Account.fromMap).toList();
  }

  Future<Account?> readAccount(int id) async {
    final db = await instance.database;
    final result = await db.query('accounts', where: 'id = ?', whereArgs: [id]);
    if (result.isNotEmpty) {
      return Account.fromMap(result.first);
    }
    return null;
  }

  Future<int> updateAccountBalance(int id, double newBalance) async {
    final db = await instance.database;
    final res = await db.update(
      'accounts',
      {'balance': newBalance},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> updateAccount(Account account) async {
    final db = await instance.database;
    final res = await db.update(
      'accounts',
      account.toMap(),
      where: 'id = ?',
      whereArgs: [account.id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> deleteAccount(int id) async {
    final db = await instance.database;
    final res = await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
    notifyDataChanged();
    return res;
  }

  // Close database
  Future close() async {
    final db = _database;
    _database = null;
    _databaseFuture = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  // --- DATABASE MANAGEMENT ---

  /// Exports the database file to a user-selected location or effective backup directory.
  Future<String?> exportDatabase({
    String? destinationDirectory,
    String? fileName,
  }) async {
    try {
      final dbPath = await getDatabasesPath();
      final path = join(dbPath, _dbName);
      final name = basename(fileName ?? 'cashflow_backup.db');

      if (kIsWeb) {
        final db = await database;
        try {
          await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
        } catch (_) {}

        final bytes = await DatabaseIoHelper.readBytes(path);
        final result = await saveBackupBytes(name, bytes);
        if (result != null) {
          await setLastBackupTimestamp(DateTime.now());
        }
        return result;
      }

      final targetDir =
          destinationDirectory ?? await getEffectiveBackupDirectory();
      final backupFilePath = await DatabaseIoHelper.copyFileToDirectory(
        path,
        targetDir,
        name,
      );
      if (backupFilePath == null) {
        throw Exception('Failed to copy database file');
      }
      await setLastBackupTimestamp(DateTime.now());

      return backupFilePath;
    } catch (e, stackTrace) {
      developer.log(
        'Export error',
        name: 'DatabaseHelper',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Imports a database file from a user-selected location.
  /// Validates SQLite header, stages to temp file, runs integrity check,
  /// and maintains a .bak rollback copy.
  Future<bool> importDatabase({List<int>? bytesForTesting}) async {
    lastImportError = null;
    try {
      final bytes = bytesForTesting ?? await pickBackupBytes();
      if (bytes == null) return false;

      // Validate SQLite magic bytes: first 16 bytes must be "SQLite format 3\0"
      const sqliteHeader = [
        0x53,
        0x51,
        0x4c,
        0x69,
        0x74,
        0x65,
        0x20,
        0x66,
        0x6f,
        0x72,
        0x6d,
        0x61,
        0x74,
        0x20,
        0x33,
        0x00,
      ];
      if (bytes.length < 16) {
        lastImportError = 'Invalid SQLite database: file is too small.';
        return false;
      }
      for (int i = 0; i < 16; i++) {
        if (bytes[i] != sqliteHeader[i]) {
          lastImportError = 'Invalid database: file is not a SQLite database.';
          return false;
        }
      }

      await close();
      _database = null;
      _databaseFuture = null;

      final dbPath = await getDatabasesPath();
      final path = join(dbPath, _dbName);
      final bakPath = join(dbPath, '$_dbName.bak');
      final tmpPath = join(dbPath, '$_dbName.tmp');

      // Create backup of current database
      await DatabaseIoHelper.copyFile(path, bakPath);

      // Stage to temp file and validate
      await DatabaseIoHelper.writeBytes(tmpPath, bytes, flush: true);

      // Verify integrity of the staged file
      final testDb = await openDatabase(
        tmpPath,
        readOnly: true,
        singleInstance: false,
      );
      try {
        final result = await testDb.rawQuery('PRAGMA integrity_check');
        final status = result.first.values.first as String;
        if (status != 'ok') {
          lastImportError =
              'Corrupted database: SQLite integrity check failed ($status).';
          await testDb.close();
          await DatabaseIoHelper.deleteFile(tmpPath);
          return false;
        }
      } finally {
        await testDb.close();
      }

      // Replace current DB with validated file
      await DatabaseIoHelper.renameFile(tmpPath, path);
      _database = null;
      _databaseFuture = null;
      await instance.database;
      notifyDataChanged();

      // Clean up backup on success
      await DatabaseIoHelper.deleteFile(bakPath);

      return true;
    } catch (e, stackTrace) {
      developer.log(
        'Import error',
        name: 'DatabaseHelper',
        error: e,
        stackTrace: stackTrace,
      );
      lastImportError ??= 'Failed to import database: $e';
      // Attempt rollback from backup
      try {
        final dbPath = await getDatabasesPath();
        final path = join(dbPath, _dbName);
        final bakPath = join(dbPath, '$_dbName.bak');
        if (await DatabaseIoHelper.fileExists(bakPath)) {
          await DatabaseIoHelper.copyFile(bakPath, path);
          await DatabaseIoHelper.deleteFile(bakPath);
        }
        _database = null;
        _databaseFuture = null;
        await instance.database;
      } catch (_) {}
      return false;
    }
  }

  // --- CATEGORY OPERATIONS ---
  Future<int> createCategory(Category category) async {
    final db = await instance.database;
    final id = await db.insert('categories', category.toMap());
    notifyDataChanged();
    return id;
  }

  Future<int> updateCategory(Category category) async {
    final db = await instance.database;
    final res = await db.update(
      'categories',
      category.toMap(),
      where: 'id = ?',
      whereArgs: [category.id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> deleteCategory(int id) async {
    final db = await instance.database;
    final res = await db.transaction((txn) async {
      await txn.update(
        'transactions',
        {'category_id': null},
        where: 'category_id = ?',
        whereArgs: [id],
      );
      return await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
    });
    notifyDataChanged();
    return res;
  }

  Future<List<Category>> readAllCategories({String? type}) async {
    final db = await instance.database;
    final result = type != null
        ? await db.query('categories', where: 'type = ?', whereArgs: [type])
        : await db.query('categories');
    return result.map(Category.fromMap).toList();
  }

  Future<List<Category>> readCategoriesByType(String type) async {
    return readAllCategories(type: type);
  }

  // --- TRANSACTION OPERATIONS ---
  /// Commits a batch of reviewed [DraftTransaction] items atomically in a single SQLite transaction.
  ///
  /// For each valid draft:
  /// - Adjusts account balance(s) based on transaction type (expense, income, or transfer).
  /// - Inserts a record into the `transactions` table.
  ///
  /// If any write fails or any draft is invalid, the entire SQLite transaction rolls back.
  /// Broadcasts a single [notifyDataChanged] revision increment upon successful batch completion.
  Future<List<int>> commitDraftTransactions(
    List<DraftTransaction> drafts,
  ) async {
    if (drafts.isEmpty) return [];

    final db = await instance.database;
    final insertedIds = <int>[];

    await db.transaction((txn) async {
      for (var i = 0; i < drafts.length; i++) {
        final draft = drafts[i];
        if (!draft.isValid) {
          throw ArgumentError(
            'Cannot commit invalid DraftTransaction (id: ${draft.id}, amount: ${draft.amount}, accountId: ${draft.accountId}, type: ${draft.type})',
          );
        }
        _validateAmount(draft.amount);

        final accountId = draft.accountId!;
        await _requireAccount(txn, accountId);

        String resolvedDate = draft.date;
        if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(resolvedDate)) {
          final now = DateTime.now().add(Duration(milliseconds: i));
          final todayStr =
              '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
          if (resolvedDate == todayStr) {
            resolvedDate = now.toIso8601String();
          } else {
            final parts = resolvedDate.split('-');
            final y = int.parse(parts[0]);
            final m = int.parse(parts[1]);
            final d = int.parse(parts[2]);
            resolvedDate = DateTime(
              y,
              m,
              d,
              now.hour,
              now.minute,
              now.second,
              now.millisecond,
            ).toIso8601String();
          }
        }

        if (draft.isTransfer) {
          if (draft.categoryId != null) {
            throw ArgumentError(
              'Transfer drafts cannot have a category assigned',
            );
          }
          final destAccountId = draft.destinationAccountId!;
          if (accountId == destAccountId) {
            throw ArgumentError('Transfer accounts must be different');
          }
          await _requireAccount(txn, destAccountId);
          await _adjustAccountBalance(txn, accountId, -draft.amount);
          await _adjustAccountBalance(txn, destAccountId, draft.amount);

          final id = await txn.insert('transactions', {
            'account_id': accountId,
            'destination_account_id': destAccountId,
            'category_id': null,
            'goal_id': null,
            'amount': draft.amount,
            'date': resolvedDate,
            'note': draft.note,
            'type': 'transfer',
          });
          insertedIds.add(id);
        } else if (draft.isIncome) {
          if (draft.categoryId != null) {
            final cat = await _requireCategory(txn, draft.categoryId!);
            final catType = (cat['type'] as String?) ?? 'expense';
            if (catType != 'income') {
              throw ArgumentError(
                'Cannot commit income transaction with non-income category: ${cat['name']}',
              );
            }
          }
          await _adjustAccountBalance(txn, accountId, draft.amount);

          final id = await txn.insert('transactions', {
            'account_id': accountId,
            'destination_account_id': null,
            'category_id': draft.categoryId,
            'goal_id': null,
            'amount': draft.amount,
            'date': resolvedDate,
            'note': draft.note,
            'type': 'income',
          });
          insertedIds.add(id);
        } else {
          if (draft.categoryId != null) {
            final cat = await _requireCategory(txn, draft.categoryId!);
            final catType = (cat['type'] as String?) ?? 'expense';
            if (catType != 'expense') {
              throw ArgumentError(
                'Cannot commit expense transaction with non-expense category: ${cat['name']}',
              );
            }
          }
          await _adjustAccountBalance(txn, accountId, -draft.amount);

          final id = await txn.insert('transactions', {
            'account_id': accountId,
            'destination_account_id': null,
            'category_id': draft.categoryId,
            'goal_id': null,
            'amount': draft.amount,
            'date': resolvedDate,
            'note': draft.note,
            'type': 'expense',
          });
          insertedIds.add(id);
        }
      }
    });

    notifyDataChanged();
    return insertedIds;
  }

  Future<int> insertTransaction(TransactionModel transaction) async {
    final db = await instance.database;
    final id = await db.insert('transactions', transaction.toMap());
    notifyDataChanged();
    return id;
  }

  /// Atomically creates a transaction from a [TransactionModel], applying all balance and allocation effects.
  Future<int> createTransaction(TransactionModel transaction) async {
    _validateAmount(transaction.amount);
    final db = await instance.database;
    final id = await db.transaction((txn) async {
      await _requireAccount(txn, transaction.accountId);
      if (transaction.destinationAccountId != null) {
        await _requireAccount(txn, transaction.destinationAccountId!);
      }
      if (transaction.categoryId != null) {
        await _requireCategory(txn, transaction.categoryId!);
      }
      if (transaction.goalId != null) {
        await _requireGoal(txn, transaction.goalId!);
      }

      final id = await txn.insert('transactions', transaction.toMap());
      final insertedTx = transaction.copyWith(id: id);
      await _applyTransactionEffects(txn, insertedTx);
      return id;
    });
    notifyDataChanged();
    return id;
  }

  Future<int> createExpenseTransaction({
    required int accountId,
    required int categoryId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    return _createTransaction(
      accountId: accountId,
      categoryId: categoryId,
      amount: amount,
      date: date,
      note: note,
      type: 'expense',
      updateAccount: -amount,
    );
  }

  Future<int> createIncomeTransaction({
    required int accountId,
    required double amount,
    required String date,
    int? categoryId,
    String note = '',
  }) async {
    return _createTransaction(
      accountId: accountId,
      categoryId: categoryId,
      amount: amount,
      date: date,
      note: note,
      type: 'income',
      updateAccount: amount,
    );
  }

  Future<int> createTransferTransaction({
    required int sourceAccountId,
    required int destinationAccountId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    _validateAmount(amount);
    if (sourceAccountId == destinationAccountId) {
      throw ArgumentError('Transfer accounts must be different');
    }

    final db = await instance.database;
    final id = await db.transaction((txn) async {
      await _requireAccount(txn, sourceAccountId);
      await _requireAccount(txn, destinationAccountId);
      await _adjustAccountBalance(txn, sourceAccountId, -amount);
      await _adjustAccountBalance(txn, destinationAccountId, amount);
      return txn.insert('transactions', {
        'account_id': sourceAccountId,
        'destination_account_id': destinationAccountId,
        'category_id': null,
        'goal_id': null,
        'amount': amount,
        'date': date,
        'note': note,
        'type': 'transfer',
      });
    });
    notifyDataChanged();
    return id;
  }

  Future<int> createGoalLockTransaction({
    required int goalId,
    required int accountId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    _validateAmount(amount);
    final db = await instance.database;
    final id = await db.transaction((txn) async {
      final account = await txn.query(
        'accounts',
        columns: ['id', 'balance'],
        where: 'id = ?',
        whereArgs: [accountId],
      );
      if (account.isEmpty) throw StateError('Account not found: $accountId');
      final accountBalance = (account.first['balance'] as num).toDouble();
      final lockedResult = await txn.rawQuery(
        'SELECT SUM(amount) as total FROM locked_allocations WHERE account_id = ?',
        [accountId],
      );
      final currentLocked = (lockedResult.first['total'] as num? ?? 0)
          .toDouble();
      if (currentLocked + amount > accountBalance) {
        throw StateError('Insufficient account funds to lock');
      }

      await _requireGoal(txn, goalId);
      final existingLock = await txn.query(
        'locked_allocations',
        where: 'goal_id = ? AND account_id = ?',
        whereArgs: [goalId, accountId],
        limit: 1,
      );
      if (existingLock.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE locked_allocations SET amount = amount + ? WHERE id = ?',
          [amount, existingLock.first['id']],
        );
      } else {
        await txn.insert('locked_allocations', {
          'goal_id': goalId,
          'account_id': accountId,
          'amount': amount,
        });
      }
      await txn.rawUpdate(
        'UPDATE goals SET current_saved = current_saved + ? WHERE id = ?',
        [amount, goalId],
      );
      return txn.insert('transactions', {
        'account_id': accountId,
        'destination_account_id': null,
        'category_id': null,
        'goal_id': goalId,
        'amount': amount,
        'date': date,
        'note': note,
        'type': 'goal_lock',
      });
    });
    notifyDataChanged();
    return id;
  }

  Future<List<int>> createMultiAccountGoalUnlockTransactions({
    required int goalId,
    required Map<int, double> amountsPerAccount,
    required String date,
    String note = '',
  }) async {
    if (amountsPerAccount.isEmpty) {
      throw ArgumentError('Amounts per account cannot be empty');
    }
    double totalAmount = 0.0;
    for (final entry in amountsPerAccount.entries) {
      _validateAmount(entry.value);
      totalAmount += entry.value;
    }

    final db = await instance.database;
    final ids = await db.transaction((txn) async {
      await _requireGoal(txn, goalId);

      final createdIds = <int>[];
      for (final entry in amountsPerAccount.entries) {
        final accountId = entry.key;
        final amount = entry.value;

        await _requireAccount(txn, accountId);
        final lock = await _requireLockedAllocation(txn, goalId, accountId);
        final lockedAmount = (lock['amount'] as num).toDouble();
        if (lockedAmount < amount) {
          throw StateError('Insufficient locked funds in account $accountId');
        }

        await _reduceLockedAllocationByGoalAndAccount(
          txn,
          goalId,
          accountId,
          amount,
        );

        final id = await txn.insert('transactions', {
          'account_id': accountId,
          'destination_account_id': null,
          'category_id': null,
          'goal_id': goalId,
          'amount': amount,
          'date': date,
          'note': note,
          'type': 'goal_unlock',
        });
        createdIds.add(id);
      }

      await txn.rawUpdate(
        'UPDATE goals SET current_saved = MAX(0.0, current_saved - ?) WHERE id = ?',
        [totalAmount, goalId],
      );

      return createdIds;
    });

    notifyDataChanged();
    return ids;
  }

  Future<int> createGoalUnlockTransaction({
    required int goalId,
    required int accountId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    final ids = await createMultiAccountGoalUnlockTransactions(
      goalId: goalId,
      amountsPerAccount: {accountId: amount},
      date: date,
      note: note,
    );
    return ids.first;
  }

  Future<List<int>> createMultiAccountGoalPaymentTransactions({
    required int goalId,
    required Map<int, double> amountsPerAccount,
    required String date,
    int? categoryId,
    String note = '',
  }) async {
    if (amountsPerAccount.isEmpty) {
      throw ArgumentError('Amounts per account cannot be empty');
    }
    double totalAmount = 0.0;
    for (final entry in amountsPerAccount.entries) {
      _validateAmount(entry.value);
      totalAmount += entry.value;
    }

    final db = await instance.database;
    final ids = await db.transaction((txn) async {
      await _requireGoal(txn, goalId);
      if (categoryId != null) {
        await _requireCategory(txn, categoryId);
      }

      final createdIds = <int>[];
      for (final entry in amountsPerAccount.entries) {
        final accountId = entry.key;
        final amount = entry.value;

        await _requireAccount(txn, accountId);
        final accRes = await txn.query(
          'accounts',
          columns: ['balance'],
          where: 'id = ?',
          whereArgs: [accountId],
        );
        final accountBalance = (accRes.first['balance'] as num).toDouble();
        if (accountBalance < amount) {
          throw StateError(
            'Insufficient account balance in account $accountId',
          );
        }

        final lock = await _requireLockedAllocation(txn, goalId, accountId);
        final lockedAmount = (lock['amount'] as num).toDouble();
        if (lockedAmount < amount) {
          throw StateError('Insufficient locked funds in account $accountId');
        }

        await _adjustAccountBalance(txn, accountId, -amount);
        await _reduceLockedAllocationByGoalAndAccount(
          txn,
          goalId,
          accountId,
          amount,
        );

        final id = await txn.insert('transactions', {
          'account_id': accountId,
          'destination_account_id': null,
          'category_id': categoryId,
          'goal_id': goalId,
          'amount': amount,
          'date': date,
          'note': note,
          'type': 'goal_payment',
        });
        createdIds.add(id);
      }

      await txn.rawUpdate(
        'UPDATE goals SET current_saved = MAX(0.0, current_saved - ?) WHERE id = ?',
        [totalAmount, goalId],
      );

      return createdIds;
    });

    notifyDataChanged();
    return ids;
  }

  Future<int> createGoalPaymentTransaction({
    required int goalId,
    required int accountId,
    required double amount,
    required String date,
    int? categoryId,
    String note = '',
  }) async {
    final ids = await createMultiAccountGoalPaymentTransactions(
      goalId: goalId,
      amountsPerAccount: {accountId: amount},
      date: date,
      categoryId: categoryId,
      note: note,
    );
    return ids.first;
  }

  Future<int> _createTransaction({
    required int accountId,
    int? categoryId,
    required double amount,
    required String date,
    required String note,
    required String type,
    required double updateAccount,
  }) async {
    _validateAmount(amount);
    final db = await instance.database;
    final id = await db.transaction((txn) async {
      await _requireAccount(txn, accountId);
      if (categoryId != null) {
        await _requireCategory(txn, categoryId);
      }
      final txModel = TransactionModel(
        accountId: accountId,
        categoryId: categoryId,
        amount: amount,
        date: date,
        note: note,
        type: type,
      );
      final id = await txn.insert('transactions', txModel.toMap());
      final insertedTx = txModel.copyWith(id: id);
      await _applyTransactionEffects(txn, insertedTx);
      return id;
    });
    notifyDataChanged();
    return id;
  }

  void _validateAmount(double amount) {
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Amount must be greater than zero');
    }
  }

  Future<void> _requireAccount(Transaction txn, int accountId) async {
    final result = await txn.query(
      'accounts',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (result.isEmpty) throw StateError('Account not found: $accountId');
  }

  Future<Map<String, dynamic>> _requireCategory(
    Transaction txn,
    int categoryId,
  ) async {
    final result = await txn.query(
      'categories',
      columns: ['id', 'name', 'type', 'monthly_budget'],
      where: 'id = ?',
      whereArgs: [categoryId],
    );
    if (result.isEmpty) throw StateError('Category not found: $categoryId');
    return result.first;
  }

  Future<void> _requireGoal(Transaction txn, int goalId) async {
    final result = await txn.query(
      'goals',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [goalId],
    );
    if (result.isEmpty) throw StateError('Goal not found: $goalId');
  }

  Future<Map<String, Object?>> _requireLockedAllocation(
    Transaction txn,
    int goalId,
    int accountId,
  ) async {
    final result = await txn.rawQuery(
      '''
      SELECT SUM(amount) as amount, MIN(id) as id
      FROM locked_allocations
      WHERE goal_id = ? AND account_id = ?
      ''',
      [goalId, accountId],
    );
    if (result.isEmpty || result.first['amount'] == null) {
      throw StateError('No locked funds found for this goal and account');
    }
    return Map<String, Object?>.from(result.first);
  }

  Future<void> _adjustAccountBalance(
    Transaction txn,
    int accountId,
    double adjustment,
  ) async {
    final acc = await txn.query(
      'accounts',
      columns: ['type', 'balance', 'name'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (acc.isEmpty) return;
    final type = acc.first['type'] as String?;
    final currentBalance = (acc.first['balance'] as num).toDouble();
    final name = acc.first['name'] as String? ?? 'Account';

    if (type == 'Credit Card') {
      // For credit cards, balance is liability.
      // Negative adjustment (expense) increases liability; positive adjustment (payment) decreases liability.
      await txn.rawUpdate(
        'UPDATE accounts SET balance = MAX(0.0, balance - ?) WHERE id = ?',
        [adjustment, accountId],
      );
    } else {
      if (adjustment < 0 && (currentBalance + adjustment) < -0.0001) {
        throw StateError(
          'Transaction amount exceeds account balance for $name (current balance: ₹${currentBalance.toStringAsFixed(2)}, requested: ₹${(-adjustment).toStringAsFixed(2)}).',
        );
      }
      await txn.rawUpdate(
        'UPDATE accounts SET balance = balance + ? WHERE id = ?',
        [adjustment, accountId],
      );
    }
  }

  Future<void> _reduceLockedAllocationByCreditCard(
    Transaction txn,
    int creditCardId,
    double amount,
  ) async {
    final locks = await txn.query(
      'locked_allocations',
      where: 'credit_card_id = ?',
      whereArgs: [creditCardId],
      orderBy: 'id DESC',
    );
    double remaining = amount;
    for (final lock in locks) {
      if (remaining <= 0) break;
      final lockId = lock['id'] as int;
      final lockAmount = (lock['amount'] as num).toDouble();
      if (lockAmount <= remaining) {
        await txn.delete(
          'locked_allocations',
          where: 'id = ?',
          whereArgs: [lockId],
        );
        remaining -= lockAmount;
      } else {
        await txn.update(
          'locked_allocations',
          {'amount': lockAmount - remaining},
          where: 'id = ?',
          whereArgs: [lockId],
        );
        remaining = 0;
      }
    }
  }

  Future<void> _reduceLockedAllocationByCreditCardAndAccount(
    Transaction txn,
    int creditCardId,
    int accountId,
    double amount,
  ) async {
    final locks = await txn.query(
      'locked_allocations',
      where: 'credit_card_id = ? AND account_id = ?',
      whereArgs: [creditCardId, accountId],
      orderBy: 'id DESC',
    );
    double remaining = amount;
    for (final lock in locks) {
      if (remaining <= 0) break;
      final lockId = lock['id'] as int;
      final lockAmount = (lock['amount'] as num).toDouble();
      if (lockAmount <= remaining + 0.0001) {
        await txn.delete(
          'locked_allocations',
          where: 'id = ?',
          whereArgs: [lockId],
        );
        remaining -= lockAmount;
      } else {
        await txn.update(
          'locked_allocations',
          {'amount': lockAmount - remaining},
          where: 'id = ?',
          whereArgs: [lockId],
        );
        remaining = 0;
      }
    }
  }

  Future<void> _restoreCreditCardLockedAllocation(
    Transaction txn,
    int creditCardId,
    int accountId,
    double amount,
  ) async {
    final existing = await txn.query(
      'locked_allocations',
      where: 'credit_card_id = ? AND account_id = ?',
      whereArgs: [creditCardId, accountId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await txn.rawUpdate(
        'UPDATE locked_allocations SET amount = amount + ? WHERE id = ?',
        [amount, existing.first['id']],
      );
    } else {
      await txn.insert('locked_allocations', {
        'goal_id': null,
        'credit_card_id': creditCardId,
        'account_id': accountId,
        'amount': amount,
      });
    }
  }

  /// Fetches transactions with optional type and calendar-period filters.
  Future<List<Map<String, dynamic>>> getTransactionHistory({
    String? type,
    int? month,
    int? year,
    DateTime? startDate,
    DateTime? endDate,
    int? goalId,
  }) async {
    final db = await instance.database;
    final where = <String>[];
    final whereArgs = <Object?>[];

    if (goalId != null) {
      where.add('t.goal_id = ?');
      whereArgs.add(goalId);
    }
    if (type != null) {
      where.add('t.type = ?');
      whereArgs.add(type);
    }
    if (month != null) {
      where.add("CAST(strftime('%m', t.date) AS INTEGER) = ?");
      whereArgs.add(month);
    }
    if (year != null) {
      where.add("CAST(strftime('%Y', t.date) AS INTEGER) = ?");
      whereArgs.add(year);
    }
    if (startDate != null) {
      final startStr =
          '${startDate.year.toString().padLeft(4, '0')}-${startDate.month.toString().padLeft(2, '0')}-${startDate.day.toString().padLeft(2, '0')}';
      where.add('substr(t.date, 1, 10) >= ?');
      whereArgs.add(startStr);
    }
    if (endDate != null) {
      final endStr =
          '${endDate.year.toString().padLeft(4, '0')}-${endDate.month.toString().padLeft(2, '0')}-${endDate.day.toString().padLeft(2, '0')}';
      where.add('substr(t.date, 1, 10) <= ?');
      whereArgs.add(endStr);
    }

    return await db.rawQuery('''
      SELECT 
        t.id,
        t.account_id,
        t.destination_account_id,
        t.category_id,
        t.goal_id,
        t.amount,
        t.date,
        t.note,
        t.type,
        a.name AS account_name,
        destination.name AS destination_account_name,
        c.name AS category_name,
        g.name AS goal_name
      FROM transactions t
      JOIN accounts a ON t.account_id = a.id
      LEFT JOIN accounts destination ON t.destination_account_id = destination.id
      LEFT JOIN categories c ON t.category_id = c.id
      LEFT JOIN goals g ON t.goal_id = g.id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY substr(t.date, 1, 10) DESC, t.id DESC
    ''', whereArgs);
  }

  /// Fetches transactions associated with a specific goal, ordered newest first.
  Future<List<Map<String, dynamic>>> getGoalTransactions(int goalId) async {
    return getTransactionHistory(goalId: goalId);
  }

  // Helper method to subtract money from an account
  Future<void> subtractFromAccount(int accountId, double amount) async {
    final db = await instance.database;

    // 1. Get current balance and type
    final List<Map> result = await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (result.isEmpty) return;
    final double currentBalance = (result.first['balance'] as num).toDouble();
    final String type = result.first['type'] as String? ?? 'Bank';
    final String name = result.first['name'] as String? ?? 'Account';

    if (type != 'Credit Card' && (currentBalance - amount) < -0.0001) {
      throw StateError(
        'Expense amount exceeds account balance for $name (current balance: ₹${currentBalance.toStringAsFixed(2)}, requested: ₹${amount.toStringAsFixed(2)}).',
      );
    }

    final newBalance = type == 'Credit Card'
        ? currentBalance + amount
        : currentBalance - amount;

    // 2. Update with new balance
    await db.update(
      'accounts',
      {'balance': newBalance},
      where: 'id = ?',
      whereArgs: [accountId],
    );
    notifyDataChanged();
  }

  Future<void> _restoreLockedAllocation(
    Transaction txn,
    int goalId,
    int accountId,
    double amount,
  ) async {
    final existing = await txn.query(
      'locked_allocations',
      where: 'goal_id = ? AND account_id = ?',
      whereArgs: [goalId, accountId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      await txn.rawUpdate(
        'UPDATE locked_allocations SET amount = amount + ? WHERE id = ?',
        [amount, existing.first['id']],
      );
    } else {
      await txn.insert('locked_allocations', {
        'goal_id': goalId,
        'account_id': accountId,
        'amount': amount,
      });
    }
  }

  Future<void> _reduceLockedAllocationByGoalAndAccount(
    Transaction txn,
    int goalId,
    int accountId,
    double amount,
  ) async {
    final locks = await txn.query(
      'locked_allocations',
      where: 'goal_id = ? AND account_id = ?',
      whereArgs: [goalId, accountId],
      orderBy: 'id ASC',
    );
    double remaining = amount;
    for (final lock in locks) {
      if (remaining <= 0) break;
      final lockId = lock['id'] as int;
      final current = (lock['amount'] as num).toDouble();
      if (current <= remaining) {
        await txn.delete(
          'locked_allocations',
          where: 'id = ?',
          whereArgs: [lockId],
        );
        remaining -= current;
      } else {
        await txn.rawUpdate(
          'UPDATE locked_allocations SET amount = amount - ? WHERE id = ?',
          [remaining, lockId],
        );
        remaining = 0;
      }
    }
  }

  Future<void> _consolidateDuplicateGoalAllocations(DatabaseExecutor db) async {
    final tableExists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'locked_allocations'",
    );
    if (tableExists.isEmpty) return;

    final duplicates = await db.rawQuery('''
      SELECT goal_id, account_id, SUM(amount) as total_amount, MIN(id) as keep_id
      FROM locked_allocations
      WHERE goal_id IS NOT NULL
      GROUP BY goal_id, account_id
      HAVING COUNT(*) > 1
    ''');
    for (final row in duplicates) {
      final goalId = row['goal_id'] as int;
      final accountId = row['account_id'] as int;
      final totalAmount = (row['total_amount'] as num).toDouble();
      final keepId = row['keep_id'] as int;

      await db.update(
        'locked_allocations',
        {'amount': totalAmount},
        where: 'id = ?',
        whereArgs: [keepId],
      );
      await db.delete(
        'locked_allocations',
        where: 'goal_id = ? AND account_id = ? AND id != ?',
        whereArgs: [goalId, accountId, keepId],
      );
    }
  }

  Future<void> _checkUsableFunds(
    Transaction txn,
    int accountId,
    double requiredAmount,
  ) async {
    final account = await txn.query(
      'accounts',
      columns: ['id', 'balance'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (account.isEmpty) throw StateError('Account not found: $accountId');
    final accountBalance = (account.first['balance'] as num).toDouble();
    final lockedResult = await txn.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations WHERE account_id = ?',
      [accountId],
    );
    final currentLocked = (lockedResult.first['total'] as num? ?? 0).toDouble();
    if (currentLocked + requiredAmount > accountBalance) {
      throw StateError('Insufficient account funds to lock');
    }
  }

  Future<double> _getLockedAmountForGoal(
    Transaction txn,
    int goalId,
    int accountId,
  ) async {
    final res = await txn.query(
      'locked_allocations',
      columns: ['amount'],
      where: 'goal_id = ? AND account_id = ?',
      whereArgs: [goalId, accountId],
      limit: 1,
    );
    if (res.isEmpty) return 0.0;
    return (res.first['amount'] as num).toDouble();
  }

  Future<void> _applyExpenseEffect(
    Transaction txn,
    TransactionModel tx, {
    int? explicitLockBankAccountId,
    bool autoLockIfNoExplicit = true,
  }) async {
    await _adjustAccountBalance(txn, tx.accountId, -tx.amount);

    final ccRows = await txn.query(
      'credit_cards',
      where: 'account_id = ?',
      whereArgs: [tx.accountId],
    );
    if (ccRows.isNotEmpty) {
      final ccRow = ccRows.first;
      final ccId = ccRow['id'] as int;
      final autoLock = (ccRow['auto_lock'] as int? ?? 1) == 1;
      final defaultLockAcc = ccRow['default_lock_account_id'] as int?;

      final targetLockAccountId =
          explicitLockBankAccountId ??
          (autoLockIfNoExplicit && autoLock ? defaultLockAcc : null);

      if (targetLockAccountId != null) {
        await _checkUsableFunds(txn, targetLockAccountId, tx.amount);
        await txn.insert('locked_allocations', {
          'goal_id': null,
          'credit_card_id': ccId,
          'account_id': targetLockAccountId,
          'amount': tx.amount,
          'transaction_id': tx.id,
        });
      }
    }
  }

  Future<void> _reverseExpenseEffect(
    Transaction txn,
    TransactionModel tx,
  ) async {
    await _adjustAccountBalance(txn, tx.accountId, tx.amount);

    if (tx.id != null) {
      final linkedLocks = await txn.query(
        'locked_allocations',
        where: 'transaction_id = ?',
        whereArgs: [tx.id],
      );
      if (linkedLocks.isNotEmpty) {
        await txn.delete(
          'locked_allocations',
          where: 'transaction_id = ?',
          whereArgs: [tx.id],
        );
        return;
      }
    }

    final ccRows = await txn.query(
      'credit_cards',
      where: 'account_id = ?',
      whereArgs: [tx.accountId],
    );
    if (ccRows.isNotEmpty) {
      final ccId = ccRows.first['id'] as int;
      final untrackedLocks = await txn.query(
        'locked_allocations',
        where: 'credit_card_id = ? AND transaction_id IS NULL',
        whereArgs: [ccId],
      );
      if (untrackedLocks.isNotEmpty) {
        await _reduceLockedAllocationByCreditCard(txn, ccId, tx.amount);
      }
    }
  }

  Future<void> _applyTransactionEffects(
    Transaction txn,
    TransactionModel tx, {
    int? explicitLockBankAccountId,
    bool autoLockIfNoExplicit = true,
  }) async {
    switch (tx.type) {
      case 'expense':
        await _applyExpenseEffect(
          txn,
          tx,
          explicitLockBankAccountId: explicitLockBankAccountId,
          autoLockIfNoExplicit: autoLockIfNoExplicit,
        );
        break;
      case 'income':
        await _adjustAccountBalance(txn, tx.accountId, tx.amount);
        break;
      case 'transfer':
        if (tx.destinationAccountId == null) {
          throw ArgumentError('Transfer requires destination account');
        }
        if (tx.accountId == tx.destinationAccountId) {
          throw ArgumentError('Transfer accounts must be different');
        }
        await _requireAccount(txn, tx.destinationAccountId!);
        await _adjustAccountBalance(txn, tx.accountId, -tx.amount);
        await _adjustAccountBalance(txn, tx.destinationAccountId!, tx.amount);
        break;
      case 'goal_lock':
        if (tx.goalId != null) {
          await _checkUsableFunds(txn, tx.accountId, tx.amount);
          await _restoreLockedAllocation(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = current_saved + ? WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'goal_unlock':
        if (tx.goalId != null) {
          final locked = await _getLockedAmountForGoal(
            txn,
            tx.goalId!,
            tx.accountId,
          );
          if (locked < tx.amount) {
            throw StateError('Insufficient locked funds to unlock');
          }
          await _reduceLockedAllocationByGoalAndAccount(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = MAX(0.0, current_saved - ?) WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'goal_payment':
        await _adjustAccountBalance(txn, tx.accountId, -tx.amount);
        if (tx.goalId != null) {
          final locked = await _getLockedAmountForGoal(
            txn,
            tx.goalId!,
            tx.accountId,
          );
          if (locked < tx.amount) {
            throw StateError('Insufficient locked funds for goal payment');
          }
          await _reduceLockedAllocationByGoalAndAccount(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = MAX(0.0, current_saved - ?) WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'cc_payment':
        if (tx.destinationAccountId == null) {
          throw ArgumentError(
            'Credit card payment requires credit card account',
          );
        }
        await _adjustAccountBalance(txn, tx.accountId, -tx.amount);
        await _adjustAccountBalance(txn, tx.destinationAccountId!, tx.amount);
        final ccRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [tx.destinationAccountId!],
        );
        if (ccRows.isNotEmpty) {
          final ccId = ccRows.first['id'] as int;
          await _reduceLockedAllocationByCreditCard(txn, ccId, tx.amount);
        }
        break;
      case 'cc_lock':
        final targetCcAccId = tx.destinationAccountId ?? tx.accountId;
        final ccRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [targetCcAccId],
        );
        if (ccRows.isNotEmpty) {
          final ccId = ccRows.first['id'] as int;
          await _checkUsableFunds(txn, tx.accountId, tx.amount);
          await _restoreCreditCardLockedAllocation(
            txn,
            ccId,
            tx.accountId,
            tx.amount,
          );
        }
        break;
      case 'cc_unlock':
        final targetUnlockCcAccId = tx.destinationAccountId ?? tx.accountId;
        final unlockCcRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [targetUnlockCcAccId],
        );
        if (unlockCcRows.isNotEmpty) {
          final ccId = unlockCcRows.first['id'] as int;
          await _reduceLockedAllocationByCreditCardAndAccount(
            txn,
            ccId,
            tx.accountId,
            tx.amount,
          );
        }
        break;
      default:
        await _adjustAccountBalance(txn, tx.accountId, -tx.amount);
        break;
    }
  }

  Future<void> _reverseTransactionEffects(
    Transaction txn,
    TransactionModel tx,
  ) async {
    switch (tx.type) {
      case 'expense':
        await _reverseExpenseEffect(txn, tx);
        break;
      case 'income':
        await _adjustAccountBalance(txn, tx.accountId, -tx.amount);
        break;
      case 'transfer':
        await _adjustAccountBalance(txn, tx.accountId, tx.amount);
        if (tx.destinationAccountId != null) {
          await _adjustAccountBalance(
            txn,
            tx.destinationAccountId!,
            -tx.amount,
          );
        }
        break;
      case 'goal_lock':
        if (tx.goalId != null) {
          await _reduceLockedAllocationByGoalAndAccount(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = MAX(0.0, current_saved - ?) WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'goal_unlock':
        if (tx.goalId != null) {
          await _checkUsableFunds(txn, tx.accountId, tx.amount);
          await _restoreLockedAllocation(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = current_saved + ? WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'goal_payment':
        await _adjustAccountBalance(txn, tx.accountId, tx.amount);
        if (tx.goalId != null) {
          await _restoreLockedAllocation(
            txn,
            tx.goalId!,
            tx.accountId,
            tx.amount,
          );
          await txn.rawUpdate(
            'UPDATE goals SET current_saved = current_saved + ? WHERE id = ?',
            [tx.amount, tx.goalId!],
          );
        }
        break;
      case 'cc_payment':
        await _adjustAccountBalance(txn, tx.accountId, tx.amount);
        if (tx.destinationAccountId != null) {
          await _adjustAccountBalance(
            txn,
            tx.destinationAccountId!,
            -tx.amount,
          );
          final ccRows = await txn.query(
            'credit_cards',
            where: 'account_id = ?',
            whereArgs: [tx.destinationAccountId!],
          );
          if (ccRows.isNotEmpty &&
              (ccRows.first['auto_lock'] as int? ?? 1) == 1) {
            final ccId = ccRows.first['id'] as int;
            final defaultLockAcc =
                ccRows.first['default_lock_account_id'] as int? ?? tx.accountId;
            await _restoreCreditCardLockedAllocation(
              txn,
              ccId,
              defaultLockAcc,
              tx.amount,
            );
          }
        }
        break;
      case 'cc_lock':
        final targetCcAccId = tx.destinationAccountId ?? tx.accountId;
        final ccRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [targetCcAccId],
        );
        if (ccRows.isNotEmpty) {
          final ccId = ccRows.first['id'] as int;
          await _reduceLockedAllocationByCreditCardAndAccount(
            txn,
            ccId,
            tx.accountId,
            tx.amount,
          );
        }
        break;
      case 'cc_unlock':
        final targetUnlockCcAccId = tx.destinationAccountId ?? tx.accountId;
        final unlockCcRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [targetUnlockCcAccId],
        );
        if (unlockCcRows.isNotEmpty) {
          final ccId = unlockCcRows.first['id'] as int;
          await _restoreCreditCardLockedAllocation(
            txn,
            ccId,
            tx.accountId,
            tx.amount,
          );
        }
        break;
      default:
        await _adjustAccountBalance(txn, tx.accountId, tx.amount);
        break;
    }
  }

  /// Deletes a transaction and atomically reverses its effects on accounts, budgets, and goals.
  Future<void> deleteTransaction(int transactionId) async {
    final db = await instance.database;

    await db.transaction((txn) async {
      final result = await txn.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [transactionId],
        limit: 1,
      );

      if (result.isEmpty) return;

      final tx = TransactionModel.fromMap(result.first);
      await _reverseTransactionEffects(txn, tx);

      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [transactionId],
      );
    });

    notifyDataChanged();
  }

  /// Updates an existing transaction and atomically adjusts balances and allocations
  /// using the Reverse-Then-Apply (RTA) pattern.
  Future<void> updateTransaction({
    required int id,
    required double amount,
    required String date,
    required int accountId,
    int? categoryId,
    String? note,
    int? destinationAccountId,
    String? type,
  }) async {
    _validateAmount(amount);
    final db = await instance.database;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (existing.isEmpty) throw StateError('Transaction not found: $id');

      final oldTx = TransactionModel.fromMap(existing.first);

      await _requireAccount(txn, accountId);
      final resolvedDestId =
          destinationAccountId ??
          (oldTx.type == 'transfer' ? oldTx.destinationAccountId : null);
      if (resolvedDestId != null) {
        await _requireAccount(txn, resolvedDestId);
      }
      if (categoryId != null) {
        await _requireCategory(txn, categoryId);
      }

      // 1. Reverse old transaction effects completely
      await _reverseTransactionEffects(txn, oldTx);

      // 2. Build new transaction model
      final targetType = type ?? oldTx.type;
      final newTx = oldTx.copyWith(
        id: id,
        amount: amount,
        date: date,
        accountId: accountId,
        destinationAccountId: resolvedDestId,
        categoryId: categoryId,
        note: note ?? oldTx.note,
        type: targetType,
      );

      // 3. Apply new transaction effects completely
      await _applyTransactionEffects(txn, newTx);

      // 4. Update row in transactions table
      await txn.update(
        'transactions',
        {
          'account_id': newTx.accountId,
          'destination_account_id': newTx.destinationAccountId,
          'category_id': newTx.categoryId,
          'amount': newTx.amount,
          'date': newTx.date,
          'note': newTx.note,
          'type': newTx.type,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });

    notifyDataChanged();
  }

  // SEED DATA: Call this once to add default categories
  Future<void> seedDatabase() async {
    _suppressNotifications = true;
    try {
      final categories = [
        Category(name: 'Groceries', monthlyBudget: 15000, type: 'expense'),
        Category(name: 'Dining Out', monthlyBudget: 8000, type: 'expense'),
        Category(name: 'Transport', monthlyBudget: 5000, type: 'expense'),
        Category(name: 'Entertainment', monthlyBudget: 4000, type: 'expense'),
        Category(
          name: 'Utilities & Bills',
          monthlyBudget: 10000,
          type: 'expense',
        ),
        Category(name: 'Shopping', monthlyBudget: 6000, type: 'expense'),
        Category(name: 'Salary', type: 'income'),
        Category(name: 'Freelance', type: 'income'),
        Category(name: 'Investments', type: 'income'),
        Category(name: 'Rental', type: 'income'),
        Category(name: 'Gifts', type: 'income'),
        Category(name: 'Other Income', type: 'income'),
      ];
      for (var cat in categories) {
        await createCategory(cat);
      }
    } finally {
      _suppressNotifications = false;
      notifyDataChanged();
    }
  }

  /// Populates comprehensive sample data (Accounts, Goals, Categories, Transactions) for demo & testing
  Future<void> seedSampleData() async {
    _suppressNotifications = true;
    try {
      await clearAllTables();
      final salaryAccId = await createAccount(
        Account(name: 'Salary Account (HDFC)', balance: 125000.0, type: 'Bank'),
      );
      final savingsAccId = await createAccount(
        Account(
          name: 'Emergency Savings (SBI)',
          balance: 180000.0,
          type: 'Savings',
        ),
      );
      final walletAccId = await createAccount(
        Account(name: 'Cash Wallet', balance: 8500.0, type: 'Cash'),
      );

      // Credit Cards (one partially backed, one unbacked)
      final hdfcCcAccId = await createAccount(
        Account(
          name: 'HDFC Regalia Credit Card',
          balance: 0.0,
          type: 'Credit Card',
        ),
      );
      await createCreditCard(
        CreditCard(
          accountId: hdfcCcAccId,
          creditLimit: 150000.0,
          statementDay: 15,
          dueDay: 5,
          defaultLockAccountId: salaryAccId,
          autoLock: true,
        ),
      );

      final iciciCcAccId = await createAccount(
        Account(
          name: 'Amazon Pay ICICI Card',
          balance: 0.0,
          type: 'Credit Card',
        ),
      );
      await createCreditCard(
        CreditCard(
          accountId: iciciCcAccId,
          creditLimit: 100000.0,
          statementDay: 20,
          dueDay: 10,
          defaultLockAccountId: null,
          autoLock: false,
        ),
      );

      // 2. Categories
      final catGroceries = await createCategory(
        Category(name: 'Groceries', monthlyBudget: 15000),
      );
      final catDining = await createCategory(
        Category(name: 'Dining Out', monthlyBudget: 8000),
      );
      final catShopping = await createCategory(
        Category(name: 'Shopping', monthlyBudget: 7000),
      );
      final catUtilities = await createCategory(
        Category(name: 'Utilities & Bills', monthlyBudget: 10000),
      );
      final catTransport = await createCategory(
        Category(name: 'Transport & Fuel', monthlyBudget: 5000),
      );
      final catHealth = await createCategory(
        Category(name: 'Health & Medical', monthlyBudget: 4000),
      );
      final catEntertainment = await createCategory(
        Category(
          name: 'Entertainment & Leisure',
        ), // Unbudgeted optional category
      );
      final catSalary = await createCategory(
        Category(name: 'Salary', type: 'income'),
      );
      final catFreelance = await createCategory(
        Category(name: 'Freelance & Consulting', type: 'income'),
      );
      final catInvestments = await createCategory(
        Category(name: 'Investments & Dividends', type: 'income'),
      );

      // Date generation helpers
      DateTime monthOffset(
        DateTime base,
        int monthsBack,
        int day, [
        int hour = 12,
        int minute = 0,
      ]) {
        int year = base.year;
        int month = base.month - monthsBack;
        while (month <= 0) {
          month += 12;
          year -= 1;
        }
        while (month > 12) {
          month -= 12;
          year += 1;
        }
        final daysInMonth = DateTime(year, month + 1, 0).day;
        final clampedDay = day > daysInMonth ? daysInMonth : day;
        return DateTime(year, month, clampedDay, hour, minute);
      }

      final now = DateTime.now();
      final salaryDay = await getSalaryDay();
      final currentCycle = SalaryCycle.resolve(
        salaryDay: salaryDay,
        today: now,
      );
      final cycleStart = currentCycle.cycleStart;

      DateTime currentCycleDate(
        int dayOffset, [
        int hour = 12,
        int minute = 0,
      ]) {
        final d = cycleStart.add(Duration(days: dayOffset));
        final candidate = DateTime(d.year, d.month, d.day, hour, minute);
        return candidate.isAfter(now) ? now : candidate;
      }

      // 3. Sinking Funds / Goals
      final goalInsurance = await createGoal(
        Goal(
          name: 'Annual Car Insurance',
          totalTarget: 25000.0,
          targetDate: monthOffset(
            now,
            -2,
            28,
          ).toIso8601String().substring(0, 10),
          currentSaved: 0.0,
        ),
      );
      final goalVacation = await createGoal(
        Goal(
          name: 'Goa Vacation Fund',
          totalTarget: 40000.0,
          targetDate: monthOffset(
            now,
            -3,
            25,
          ).toIso8601String().substring(0, 10),
          currentSaved: 0.0,
        ),
      );
      final goalGadget = await createGoal(
        Goal(
          name: 'New Laptop (M3 Pro)',
          totalTarget: 80000.0,
          targetDate: monthOffset(
            now,
            -6,
            28,
          ).toIso8601String().substring(0, 10),
          currentSaved: 0.0,
        ),
      );
      final goalAppliance = await createGoal(
        Goal(
          name: 'Home Appliance Upgrade',
          totalTarget: 20000.0,
          targetDate: monthOffset(
            now,
            -1,
            15,
          ).toIso8601String().substring(0, 10),
          currentSaved: 0.0,
        ),
      );

      // 4. Historical Monthly Activity (Months M-5 through M-1)
      // Generates realistic spending trends, recurring salaries, and transfers.
      for (int m = 5; m >= 1; m--) {
        // Monthly Salary Credit (Day 1)
        await createIncomeTransaction(
          accountId: salaryAccId,
          categoryId: catSalary,
          amount: 95000.0,
          date: monthOffset(now, m, 1, 9, 30).toIso8601String(),
          note: 'Monthly salary deposit',
        );

        // Monthly Savings Transfer (Day 2)
        await createTransferTransaction(
          sourceAccountId: salaryAccId,
          destinationAccountId: savingsAccId,
          amount: 15000.0,
          date: monthOffset(now, m, 2, 10, 0).toIso8601String(),
          note: 'Monthly recurring savings transfer',
        );

        // Cash Withdrawal to Wallet (Day 3)
        await createTransferTransaction(
          sourceAccountId: salaryAccId,
          destinationAccountId: walletAccId,
          amount: 4000.0,
          date: monthOffset(now, m, 3, 11, 0).toIso8601String(),
          note: 'ATM cash withdrawal',
        );

        // Category Expenses with natural monthly variance for realistic trend curves
        final groceryAmounts = [12100.0, 13600.0, 11800.0, 14200.0, 12400.0];
        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catGroceries,
          amount: groceryAmounts[5 - m],
          date: monthOffset(now, m, 7, 18, 30).toIso8601String(),
          note: 'Supermarket bulk groceries & pantry stock',
        );

        final utilityAmounts = [8500.0, 9100.0, 8200.0, 9400.0, 8900.0];
        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catUtilities,
          amount: utilityAmounts[5 - m],
          date: monthOffset(now, m, 10, 14, 0).toIso8601String(),
          note: 'Electricity, water & fiber internet bill',
        );

        final transportAmounts = [3900.0, 4800.0, 3800.0, 4600.0, 4200.0];
        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catTransport,
          amount: transportAmounts[5 - m],
          date: monthOffset(now, m, 14, 8, 45).toIso8601String(),
          note: 'Monthly fuel fill-up & metro smart card',
        );

        final diningAmounts = [6200.0, 7400.0, 5900.0, 9100.0, 6800.0];
        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catDining,
          amount: (diningAmounts[5 - m] * 0.7).roundToDouble(),
          date: monthOffset(now, m, 18, 20, 15).toIso8601String(),
          note: 'Restaurants & team dinner',
        );
        await createExpenseTransaction(
          accountId: walletAccId,
          categoryId: catDining,
          amount: (diningAmounts[5 - m] * 0.3).roundToDouble(),
          date: monthOffset(now, m, 22, 13, 0).toIso8601String(),
          note: 'Weekend cafe & casual lunch',
        );

        final shoppingAmounts = [5100.0, 6900.0, 4500.0, 11200.0, 5600.0];
        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catShopping,
          amount: shoppingAmounts[5 - m],
          date: monthOffset(now, m, 24, 16, 30).toIso8601String(),
          note: m == 2
              ? 'Festive season electronics & apparel'
              : 'Clothing & household essentials',
        );

        await createExpenseTransaction(
          accountId: salaryAccId,
          categoryId: catEntertainment,
          amount: 5500.0,
          date: monthOffset(now, m, 15, 15, 0).toIso8601String(),
          note: 'Online apparel & home items',
        );

        // Cash Wallet expenses
        await createExpenseTransaction(
          accountId: walletAccId,
          categoryId: catDining,
          amount: 650.0,
          date: monthOffset(now, m, 10, 13, 0).toIso8601String(),
          note: 'Street food and coffee with colleagues',
        );
        await createExpenseTransaction(
          accountId: walletAccId,
          categoryId: catTransport,
          amount: 450.0,
          date: monthOffset(now, m, 18, 17, 30).toIso8601String(),
          note: 'Local metro & auto rickshaw rides',
        );

        // Occasional Health & Leisure spends in select months
        if (m == 1 || m == 3 || m == 5) {
          await createExpenseTransaction(
            accountId: salaryAccId,
            categoryId: catEntertainment,
            amount: 2200.0,
            date: monthOffset(now, m, 24, 19, 0).toIso8601String(),
            note: 'Movie night tickets & weekend arcade',
          );
        }
        if (m == 2 || m == 4) {
          await createExpenseTransaction(
            accountId: walletAccId,
            categoryId: catHealth,
            amount: m == 4 ? 3200.0 : 2100.0,
            date: monthOffset(now, m, 16, 11, 20).toIso8601String(),
            note: 'Pharmacy medicines & routine health checkup',
          );
        }

        if (m == 2) {
          await createIncomeTransaction(
            accountId: salaryAccId,
            categoryId: catFreelance,
            amount: 28000.0,
            date: monthOffset(now, m, 12, 15, 0).toIso8601String(),
            note: 'Freelance consulting retainer fee',
          );
        }
        if (m == 3) {
          await createIncomeTransaction(
            accountId: salaryAccId,
            categoryId: catInvestments,
            amount: 6500.0,
            date: monthOffset(now, m, 20, 14, 0).toIso8601String(),
            note: 'Quarterly dividend payout',
          );
        }
      }

      // 5. Current Month Active Activity (M0)
      // Exercises all scenario states: over-budget, full budget, on-track, untouched, unbudgeted.
      final d1 = currentCycleDate(0, 9, 0).toIso8601String();
      final d2 = currentCycleDate(1, 10, 0).toIso8601String();
      final d3 = currentCycleDate(2, 11, 0).toIso8601String();

      await createIncomeTransaction(
        accountId: salaryAccId,
        categoryId: catSalary,
        amount: 95000.0,
        date: d1,
        note: 'Monthly salary deposit',
      );
      await createTransferTransaction(
        sourceAccountId: salaryAccId,
        destinationAccountId: savingsAccId,
        amount: 12000.0,
        date: d2,
        note: 'Monthly savings transfer',
      );
      await createTransferTransaction(
        sourceAccountId: salaryAccId,
        destinationAccountId: walletAccId,
        amount: 4000.0,
        date: d3,
        note: 'ATM cash withdrawal',
      );

      // Scenario 1: On-Track Budget - Groceries (Cap: 15,000 | Spent: 7,850 | 52% on track)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catGroceries,
        amount: 4250.0,
        date: currentCycleDate(1, 17, 30).toIso8601String(),
        note: 'Supermarket weekly grocery stock',
      );
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catGroceries,
        amount: 3600.0,
        date: currentCycleDate(3, 11, 15).toIso8601String(),
        note: 'Fresh produce & organic supplies',
      );

      // Scenario 2: Over-Budget Category - Dining Out (Cap: 8,000 | Spent: 8,850 | Over by 850)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catDining,
        amount: 2850.0,
        date: currentCycleDate(2, 20, 0).toIso8601String(),
        note: 'Weekend family dinner',
      );
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catDining,
        amount: 3400.0,
        date: currentCycleDate(4, 21, 0).toIso8601String(),
        note: 'Team outing & dinner celebration',
      );
      await createExpenseTransaction(
        accountId: walletAccId,
        categoryId: catDining,
        amount: 2600.0,
        date: currentCycleDate(5, 13, 15).toIso8601String(),
        note: 'Bistro cafe & artisan bakery',
      );

      // Scenario 3: 100% Full Budget - Shopping (Cap: 7,000 | Spent: 7,000 | 0 remaining)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catShopping,
        amount: 4200.0,
        date: currentCycleDate(2, 16, 0).toIso8601String(),
        note: 'Wardrobe seasonal apparel essentials',
      );
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catShopping,
        amount: 2800.0,
        date: currentCycleDate(4, 15, 30).toIso8601String(),
        note: 'Home decor & organizer storage',
      );

      // Scenario 4: Low-Spend Budget - Transport & Fuel (Cap: 5,000 | Spent: 1,800 | 36% used)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catTransport,
        amount: 1800.0,
        date: currentCycleDate(3, 8, 30).toIso8601String(),
        note: 'Fuel station refill & metro card recharge',
      );

      // Scenario 5: Active Budget - Utilities & Bills (Cap: 10,000 | Spent: 4,800 | 48% used)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catUtilities,
        amount: 4800.0,
        date: currentCycleDate(1, 14, 0).toIso8601String(),
        note: 'Electricity & high-speed fiber broadband bill',
      );

      // Scenario 6: Untouched Category - Health & Medical (Cap: 4,000 | Spent: 0 | 100% remaining)
      // Intentionally 0 expenses in current cycle to showcase untouched category state.

      // Scenario 7: Unbudgeted Category - Entertainment & Leisure (Cap: null | Spent: 2,399)
      await createExpenseTransaction(
        accountId: salaryAccId,
        categoryId: catEntertainment,
        amount: 1499.0,
        date: currentCycleDate(2, 19, 0).toIso8601String(),
        note: 'Streaming video & music bundle subscription',
      );
      await createExpenseTransaction(
        accountId: walletAccId,
        categoryId: catEntertainment,
        amount: 900.0,
        date: currentCycleDate(5, 19, 30).toIso8601String(),
        note: 'Weekend IMAX cinema movie tickets',
      );

      // 6. Goal Sinking Fund Transactions
      // Goal 1: 100% Funded / Completed - Annual Car Insurance (Target 25k, Saved 25k) 🎉
      await createGoalLockTransaction(
        goalId: goalInsurance,
        accountId: savingsAccId,
        amount: 25000.0,
        date: currentCycleDate(1, 12, 0).toIso8601String(),
        note: 'Reserve complete annual car insurance target',
      );

      // Goal 2: In-Progress with Unlock - Goa Vacation Fund (Target 40k | Lock 20k, Unlock 3k -> Net 17k)
      await createGoalLockTransaction(
        goalId: goalVacation,
        accountId: salaryAccId,
        amount: 20000.0,
        date: currentCycleDate(2, 11, 0).toIso8601String(),
        note: 'Reserve vacation flight & hotel fund',
      );
      await createGoalUnlockTransaction(
        goalId: goalVacation,
        accountId: salaryAccId,
        amount: 3000.0,
        date: currentCycleDate(4, 14, 0).toIso8601String(),
        note: 'Release adjusted vacation booking buffer',
      );

      // Goal 3: Long-term Goal with Pacing Advice - New Laptop (Target 80k | Locked 35k)
      await createGoalLockTransaction(
        goalId: goalGadget,
        accountId: savingsAccId,
        amount: 35000.0,
        date: currentCycleDate(2, 10, 30).toIso8601String(),
        note: 'Reserve laptop upgrade allocation',
      );

      // Goal 4: Goal with Payment Executed - Home Appliance Upgrade (Target 20k | Lock 14k, Pay 5k -> Net 9k)
      await createGoalLockTransaction(
        goalId: goalAppliance,
        accountId: salaryAccId,
        amount: 14000.0,
        date: currentCycleDate(1, 11, 30).toIso8601String(),
        note: 'Reserve kitchen appliance installation fund',
      );
      await createGoalPaymentTransaction(
        goalId: goalAppliance,
        accountId: salaryAccId,
        amount: 5000.0,
        date: currentCycleDate(3, 16, 0).toIso8601String(),
        note: 'Pay advance appliance installation invoice',
      );

      // 7. Credit Card Spending & Reserves
      // Card 1: HDFC Regalia (Partially Cash-Backed: ₹18,500 owed, ₹12,000 locked in HDFC Salary, ₹6,500 unbacked)
      await createCreditCardExpenseTransaction(
        ccAccountId: hdfcCcAccId,
        categoryId: catEntertainment,
        amount: 12000.0,
        date: currentCycleDate(2, 14, 0).toIso8601String(),
        note: 'Flight tickets & weekend resort booking',
        lockBankAccountId: salaryAccId,
      );
      await createCreditCardExpenseTransaction(
        ccAccountId: hdfcCcAccId,
        categoryId: catEntertainment,
        amount: 6500.0,
        date: currentCycleDate(3, 20, 30).toIso8601String(),
        note: 'Fine dining & lounge reservation',
      );

      // Card 2: Amazon Pay ICICI (Completely Unbacked: ₹8,500 owed, ₹0 locked, ₹8,500 unbacked)
      await createCreditCardExpenseTransaction(
        ccAccountId: iciciCcAccId,
        categoryId: catEntertainment,
        amount: 5200.0,
        date: currentCycleDate(4, 16, 45).toIso8601String(),
        note: 'Amazon online gadgets order',
      );
      await createCreditCardExpenseTransaction(
        ccAccountId: iciciCcAccId,
        categoryId: catEntertainment,
        amount: 3300.0,
        date: currentCycleDate(5, 11, 20).toIso8601String(),
        note: 'Annual streaming cloud renewal',
      );
    } finally {
      _suppressNotifications = false;
      notifyDataChanged();
    }
  }

  // --- GOAL OPERATIONS ---
  Future<int> createGoal(Goal goal) async {
    final db = await instance.database;
    final id = await db.insert('goals', goal.toMap());
    notifyDataChanged();
    return id;
  }

  Future<int> updateGoal(Goal goal) async {
    final db = await instance.database;
    final res = await db.update(
      'goals',
      goal.toMap(),
      where: 'id = ?',
      whereArgs: [goal.id],
    );
    notifyDataChanged();
    return res;
  }

  Future<void> deleteGoal(int goalId) async {
    final db = await instance.database;

    await db.transaction((txn) async {
      // 1. Delete all associated locked allocations (frees locked reserves back to usable balance without double-crediting)
      await txn.delete(
        'locked_allocations',
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );

      // 2. Disassociate historical transactions referencing this goal to prevent foreign key violations
      await txn.update(
        'transactions',
        {'goal_id': null},
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );

      // 3. Delete the goal itself
      await txn.delete('goals', where: 'id = ?', whereArgs: [goalId]);
    });
    notifyDataChanged();
  }

  Future<Goal?> readGoal(int id) async {
    final db = await instance.database;
    final result = await db.query(
      'goals',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return Goal.fromMap(result.first);
  }

  Future<List<Goal>> readAllGoals() async {
    final db = await instance.database;
    final result = await db.query('goals');
    return result.map(Goal.fromMap).toList();
  }

  // Lock funds: This does TWO things:
  // 1. Adds a record to locked_allocations
  // 2. Updates the current_saved amount in goals
  Future<void> lockFunds(int goalId, int accountId, double amount) async {
    final db = await instance.database;

    // 1. Insert or update the allocation
    final existingLock = await db.query(
      'locked_allocations',
      where: 'goal_id = ? AND account_id = ?',
      whereArgs: [goalId, accountId],
      limit: 1,
    );
    if (existingLock.isNotEmpty) {
      await db.rawUpdate(
        'UPDATE locked_allocations SET amount = amount + ? WHERE id = ?',
        [amount, existingLock.first['id']],
      );
    } else {
      await db.insert('locked_allocations', {
        'goal_id': goalId,
        'account_id': accountId,
        'amount': amount,
      });
    }

    // 2. Update the goal's total saved amount
    final List<Map> goalResult = await db.query(
      'goals',
      where: 'id = ?',
      whereArgs: [goalId],
    );
    final double currentSaved = goalResult.first['current_saved'];

    await db.update(
      'goals',
      {'current_saved': currentSaved + amount},
      where: 'id = ?',
      whereArgs: [goalId],
    );
    notifyDataChanged();
  }

  // Get total locked amount across all accounts (for Dashboard usable balance)
  Future<double> getTotalLockedAmount() async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations',
    );
    return (result.first['total'] as num? ?? 0).toDouble();
  }

  /// Gets total locked amount specifically for goals (excluding credit card locks).
  Future<double> getTotalGoalLockedAmount() async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations WHERE goal_id IS NOT NULL',
    );
    return (result.first['total'] as num? ?? 0).toDouble();
  }

  /// Gets total locked amount specifically for credit card reserves.
  Future<double> getTotalCreditCardLockedAmount() async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations WHERE credit_card_id IS NOT NULL',
    );
    return (result.first['total'] as num? ?? 0).toDouble();
  }

  /// Gets the free unreserved funds available to lock in a physical account.
  Future<double> getAccountAvailableToLock(int accountId) async {
    final account = await readAccount(accountId);
    if (account == null || account.isCreditCard) return 0.0;
    final locks = await getLocksForAccount(accountId);
    final totalLocked = locks.fold<double>(0.0, (sum, l) => sum + l.amount);
    return (account.balance - totalLocked).clamp(0.0, double.infinity);
  }

  /// Gets the usable balance for an account (balance - total locked allocations).
  Future<double> getUsableBalanceForAccount(int accountId) async {
    return getAccountAvailableToLock(accountId);
  }

  // Get locked breakdown for a specific account (for Accounts screen)
  Future<List<LockedAllocation>> getLocksForAccount(int accountId) async {
    final db = await instance.database;
    final result = await db.rawQuery(
      '''
      SELECT 
        la.*, 
        g.name as goal_name,
        acc.name as credit_card_name
      FROM locked_allocations la 
      LEFT JOIN goals g ON la.goal_id = g.id 
      LEFT JOIN credit_cards cc ON la.credit_card_id = cc.id
      LEFT JOIN accounts acc ON cc.account_id = acc.id
      WHERE la.account_id = ?
    ''',
      [accountId],
    );

    return result.map(LockedAllocation.fromMap).toList();
  }

  // --- CREDIT CARD OPERATIONS ---

  Future<int> createCreditCard(CreditCard card) async {
    final db = await instance.database;
    final id = await db.insert('credit_cards', card.toMap());
    notifyDataChanged();
    return id;
  }

  Future<CreditCard?> getCreditCardByAccountId(int accountId) async {
    final db = await instance.database;
    final result = await db.query(
      'credit_cards',
      where: 'account_id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return CreditCard.fromMap(result.first);
  }

  Future<List<CreditCard>> readAllCreditCards() async {
    final db = await instance.database;
    final result = await db.query('credit_cards');
    return result.map(CreditCard.fromMap).toList();
  }

  Future<int> updateCreditCard(CreditCard card) async {
    if (card.id == null) throw ArgumentError('Credit card ID cannot be null');
    final db = await instance.database;
    final res = await db.update(
      'credit_cards',
      card.toMap(),
      where: 'id = ?',
      whereArgs: [card.id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> deleteCreditCard(int id) async {
    final db = await instance.database;
    final res = await db.delete(
      'credit_cards',
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyDataChanged();
    return res;
  }

  /// Returns total locked funds reserved for a specific credit card.
  Future<double> getLockedAmountForCreditCard(int creditCardId) async {
    final db = await instance.database;
    final res = await db.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations WHERE credit_card_id = ?',
      [creditCardId],
    );
    return (res.first['total'] as num? ?? 0.0).toDouble();
  }

  /// Records a credit card expense and optionally locks funds in a bank account.
  Future<int> createCreditCardExpenseTransaction({
    required int ccAccountId,
    required int? categoryId,
    required double amount,
    required String date,
    required String note,
    int? lockBankAccountId,
  }) async {
    _validateAmount(amount);
    final db = await instance.database;

    final txId = await db.transaction((txn) async {
      await _requireAccount(txn, ccAccountId);
      if (categoryId != null) {
        await _requireCategory(txn, categoryId);
      }

      // 1. Adjust CC balance (increases liability)
      await _adjustAccountBalance(txn, ccAccountId, -amount);

      // 2. Insert expense transaction
      final id = await txn.insert('transactions', {
        'account_id': ccAccountId,
        'destination_account_id': null,
        'category_id': categoryId,
        'goal_id': null,
        'amount': amount,
        'date': date,
        'note': note,
        'type': 'expense',
      });

      // 3. Lock funds in bank account if specified
      if (lockBankAccountId != null) {
        // Verify unreserved funds before locking
        await _checkUsableFunds(txn, lockBankAccountId, amount);

        final ccRows = await txn.query(
          'credit_cards',
          where: 'account_id = ?',
          whereArgs: [ccAccountId],
        );
        if (ccRows.isNotEmpty) {
          final ccId = ccRows.first['id'] as int;
          await txn.insert('locked_allocations', {
            'goal_id': null,
            'credit_card_id': ccId,
            'account_id': lockBankAccountId,
            'amount': amount,
            'transaction_id': id,
          });
        }
      }

      return id;
    });

    notifyDataChanged();
    return txId;
  }

  /// Pays a credit card bill from a bank account, releasing matching locked funds.
  Future<int> payCreditCardBill({
    required int ccAccountId,
    required int bankAccountId,
    required double amount,
    String? date,
    String? note,
  }) async {
    _validateAmount(amount);
    final db = await instance.database;

    final txId = await db.transaction((txn) async {
      await _requireAccount(txn, ccAccountId);
      await _requireAccount(txn, bankAccountId);

      // 1. Deduct money from bank account
      await _adjustAccountBalance(txn, bankAccountId, -amount);

      // 2. Reduce credit card outstanding liability
      await _adjustAccountBalance(txn, ccAccountId, amount);

      // 3. Release locked funds for this credit card
      final ccRows = await txn.query(
        'credit_cards',
        where: 'account_id = ?',
        whereArgs: [ccAccountId],
      );
      if (ccRows.isNotEmpty) {
        final ccId = ccRows.first['id'] as int;
        await _reduceLockedAllocationByCreditCard(txn, ccId, amount);
      }

      // 4. Record cc_payment transaction
      return await txn.insert('transactions', {
        'account_id': bankAccountId,
        'destination_account_id': ccAccountId,
        'category_id': null,
        'goal_id': null,
        'amount': amount,
        'date': date ?? DateTime.now().toIso8601String(),
        'note': note != null && note.isNotEmpty
            ? note
            : 'Credit Card Bill Payment',
        'type': 'cc_payment',
      });
    });

    notifyDataChanged();
    return txId;
  }

  /// Returns locked allocations for a specific credit card across bank accounts.
  Future<List<Map<String, dynamic>>> getCreditCardLockedAllocations(
    int creditCardId,
  ) async {
    final db = await instance.database;
    return await db.rawQuery(
      '''
      SELECT SUM(la.amount) as amount, a.name as account_name, MIN(la.id) as lock_id, la.account_id
      FROM locked_allocations la
      JOIN accounts a ON la.account_id = a.id
      WHERE la.credit_card_id = ?
      GROUP BY la.account_id, a.name
      ''',
      [creditCardId],
    );
  }

  /// Manually locks funds in a bank account for a credit card bill.
  Future<int> createCreditCardLockTransaction({
    required int creditCardId,
    required int bankAccountId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    _validateAmount(amount);
    final db = await instance.database;

    final txId = await db.transaction((txn) async {
      final ccRows = await txn.query(
        'credit_cards',
        where: 'id = ?',
        whereArgs: [creditCardId],
      );
      if (ccRows.isEmpty) {
        throw StateError('Credit card not found: $creditCardId');
      }
      final ccAccountId = ccRows.first['account_id'] as int;

      await _requireAccount(txn, bankAccountId);
      await _checkUsableFunds(txn, bankAccountId, amount);

      final existing = await txn.query(
        'locked_allocations',
        where: 'credit_card_id = ? AND account_id = ?',
        whereArgs: [creditCardId, bankAccountId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE locked_allocations SET amount = amount + ? WHERE id = ?',
          [amount, existing.first['id']],
        );
      } else {
        await txn.insert('locked_allocations', {
          'goal_id': null,
          'credit_card_id': creditCardId,
          'account_id': bankAccountId,
          'amount': amount,
        });
      }

      return txn.insert('transactions', {
        'account_id': bankAccountId,
        'destination_account_id': ccAccountId,
        'category_id': null,
        'goal_id': null,
        'amount': amount,
        'date': date,
        'note': note.isNotEmpty ? note : 'Locked for credit card reserve',
        'type': 'cc_lock',
      });
    });

    notifyDataChanged();
    return txId;
  }

  /// Manually unlocks funds previously reserved for a credit card in a bank account.
  Future<int> createCreditCardUnlockTransaction({
    required int creditCardId,
    required int bankAccountId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    _validateAmount(amount);
    final db = await instance.database;

    final txId = await db.transaction((txn) async {
      final ccRows = await txn.query(
        'credit_cards',
        where: 'id = ?',
        whereArgs: [creditCardId],
      );
      if (ccRows.isEmpty) {
        throw StateError('Credit card not found: $creditCardId');
      }
      final ccAccountId = ccRows.first['account_id'] as int;

      await _requireAccount(txn, bankAccountId);

      final existing = await txn.query(
        'locked_allocations',
        where: 'credit_card_id = ? AND account_id = ?',
        whereArgs: [creditCardId, bankAccountId],
      );
      final currentLocked = existing.fold<double>(
        0.0,
        (sum, row) => sum + (row['amount'] as num).toDouble(),
      );
      if (currentLocked < amount - 0.0001) {
        throw StateError(
          'Insufficient locked funds in bank account for this card',
        );
      }

      await _reduceLockedAllocationByCreditCardAndAccount(
        txn,
        creditCardId,
        bankAccountId,
        amount,
      );

      return txn.insert('transactions', {
        'account_id': bankAccountId,
        'destination_account_id': ccAccountId,
        'category_id': null,
        'goal_id': null,
        'amount': amount,
        'date': date,
        'note': note.isNotEmpty ? note : 'Unlocked from credit card reserve',
        'type': 'cc_unlock',
      });
    });

    notifyDataChanged();
    return txId;
  }

  /// Unlocks credit card funds across multiple bank accounts.
  Future<List<int>> createMultiAccountCreditCardUnlockTransactions({
    required int creditCardId,
    required Map<int, double> amountsPerAccount,
    required String date,
    String note = '',
  }) async {
    if (amountsPerAccount.isEmpty) {
      throw ArgumentError('Amounts per account cannot be empty');
    }
    for (final entry in amountsPerAccount.entries) {
      _validateAmount(entry.value);
    }

    final db = await instance.database;
    final ids = await db.transaction((txn) async {
      final ccRows = await txn.query(
        'credit_cards',
        where: 'id = ?',
        whereArgs: [creditCardId],
      );
      if (ccRows.isEmpty) {
        throw StateError('Credit card not found: $creditCardId');
      }
      final ccAccountId = ccRows.first['account_id'] as int;

      final createdIds = <int>[];
      for (final entry in amountsPerAccount.entries) {
        final bankAccountId = entry.key;
        final amount = entry.value;

        await _requireAccount(txn, bankAccountId);

        final existing = await txn.query(
          'locked_allocations',
          where: 'credit_card_id = ? AND account_id = ?',
          whereArgs: [creditCardId, bankAccountId],
        );
        final currentLocked = existing.fold<double>(
          0.0,
          (sum, row) => sum + (row['amount'] as num).toDouble(),
        );
        if (currentLocked < amount - 0.0001) {
          throw StateError(
            'Insufficient locked funds in bank account $bankAccountId',
          );
        }

        await _reduceLockedAllocationByCreditCardAndAccount(
          txn,
          creditCardId,
          bankAccountId,
          amount,
        );

        final id = await txn.insert('transactions', {
          'account_id': bankAccountId,
          'destination_account_id': ccAccountId,
          'category_id': null,
          'goal_id': null,
          'amount': amount,
          'date': date,
          'note': note.isNotEmpty ? note : 'Unlocked from credit card reserve',
          'type': 'cc_unlock',
        });
        createdIds.add(id);
      }
      return createdIds;
    });

    notifyDataChanged();
    return ids;
  }

  Future<List<Map<String, dynamic>>> getGoalContributions(int goalId) async {
    final db = await instance.database;
    await _consolidateDuplicateGoalAllocations(db);
    return await db.rawQuery(
      '''
      SELECT SUM(la.amount) as amount, a.name as account_name, MIN(la.id) as lock_id, la.account_id
      FROM locked_allocations la
      JOIN accounts a ON la.account_id = a.id
      WHERE la.goal_id = ?
      GROUP BY la.account_id, a.name
      ORDER BY a.name ASC
      ''',
      [goalId],
    );
  }

  /// Processes a payment for a goal.
  /// Moves money from "Locked" to "Spent" atomically and logs a typed goal_payment transaction.
  Future<int> payBill(
    int goalId,
    int accountId,
    double amount, {
    int? categoryId,
    String? date,
    String note = '',
  }) async {
    return createGoalPaymentTransaction(
      goalId: goalId,
      accountId: accountId,
      amount: amount,
      date: date ?? DateTime.now().toIso8601String(),
      categoryId: categoryId,
      note: note.isNotEmpty ? note : 'Payment for goal',
    );
  }

  // --- CORE CALCULATION LOGIC ---

  /// Calculates usable cash after excluding funds locked for goals.
  /// Calculates usable cash after excluding funds locked for goals and CC bills.
  /// Credit card balances represent liabilities and are excluded from physical cash.
  Future<double> calculateUsableBalance() async {
    final db = await instance.database;

    // 1. Sum of all physical cash / bank account balances
    final accountResult = await db.rawQuery(
      "SELECT SUM(balance) as total FROM accounts WHERE type != 'Credit Card'",
    );
    final double totalPhysical = (accountResult.first['total'] as num? ?? 0)
        .toDouble();

    // 2. Total locked for goals and CC bills
    final lockedResult = await db.rawQuery(
      'SELECT SUM(amount) as total FROM locked_allocations',
    );
    final double totalLocked = (lockedResult.first['total'] as num? ?? 0)
        .toDouble();

    return (totalPhysical - totalLocked).clamp(0.0, double.infinity);
  }

  /// Calculates total physical cash (excluding credit card liabilities).
  Future<double> calculatePhysicalBalance() async {
    final db = await instance.database;
    final res = await db.rawQuery(
      "SELECT SUM(balance) as total FROM accounts WHERE type != 'Credit Card'",
    );
    return (res.first['total'] as num? ?? 0.0).toDouble();
  }

  /// Calculates total outstanding credit card liabilities.
  Future<double> getTotalCreditCardOutstanding() async {
    final db = await instance.database;
    final res = await db.rawQuery(
      "SELECT SUM(balance) as total FROM accounts WHERE type = 'Credit Card'",
    );
    return (res.first['total'] as num? ?? 0.0).toDouble();
  }

  /// Gets the total spent in a specific category for the specified calendar month and year,
  /// or for a given [SalaryCycle].
  /// Only includes transactions with type 'expense'.
  /// Defaults to the current month and year if both [cycle] and [month] are omitted.
  Future<double> getCategorySpendingForMonth(
    int categoryId, {
    int? month,
    int? year,
    SalaryCycle? cycle,
  }) async {
    final db = await instance.database;
    String whereClause;
    List<dynamic> whereArgs;

    if (cycle != null) {
      whereClause = "WHERE category_id = ? AND type = 'expense' AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?";
      whereArgs = [categoryId, cycle.startDateString, cycle.endDateString];
    } else {
      final now = DateTime.now();
      final targetYear = year ?? now.year;
      final targetMonth = month ?? now.month;
      final monthStr = '$targetYear-${targetMonth.toString().padLeft(2, '0')}';
      whereClause = "WHERE category_id = ? AND type = 'expense' AND SUBSTR(date, 1, 7) = ?";
      whereArgs = [categoryId, monthStr];
    }

    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM transactions $whereClause',
      whereArgs,
    );

    return (result.first['total'] as num? ?? 0).toDouble();
  }

  /// Gets the total spent in a specific category for the current month or active salary cycle.
  /// Used to calculate budget progress.
  Future<double> getCategorySpendingForCurrentMonth(
    int categoryId, {
    SalaryCycle? cycle,
  }) async {
    return getCategorySpendingForMonth(categoryId, cycle: cycle);
  }

  /// Gets monthly expense spending for all categories for a given calendar month and year,
  /// or for a given [SalaryCycle].
  /// Returns a `Map<categoryId, totalExpense>`.
  /// Only includes transactions with type 'expense'.
  Future<Map<int, double>> getMonthlySpendingByCategoryId({
    int? month,
    int? year,
    SalaryCycle? cycle,
  }) async {
    final db = await instance.database;
    String whereClause;
    List<dynamic> whereArgs;

    if (cycle != null) {
      whereClause = "WHERE category_id IS NOT NULL AND type = 'expense' AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?";
      whereArgs = [cycle.startDateString, cycle.endDateString];
    } else {
      final now = DateTime.now();
      final targetYear = year ?? now.year;
      final targetMonth = month ?? now.month;
      final monthStr = '$targetYear-${targetMonth.toString().padLeft(2, '0')}';
      whereClause = "WHERE category_id IS NOT NULL AND type = 'expense' AND SUBSTR(date, 1, 7) = ?";
      whereArgs = [monthStr];
    }

    final result = await db.rawQuery(
      'SELECT category_id, SUM(amount) as total FROM transactions '
      '$whereClause '
      'GROUP BY category_id',
      whereArgs,
    );

    final map = <int, double>{};
    for (final row in result) {
      final catId = row['category_id'] as int?;
      if (catId != null) {
        map[catId] = (row['total'] as num? ?? 0).toDouble();
      }
    }
    return map;
  }

  /// Gets income totals grouped by category_id for a given cycle or month.
  Future<Map<int, double>> getMonthlyIncomeByCategoryId({
    int? month,
    int? year,
    SalaryCycle? cycle,
  }) async {
    final db = await instance.database;
    String whereClause;
    List<dynamic> whereArgs;

    if (cycle != null) {
      whereClause = "WHERE category_id IS NOT NULL AND type = 'income' AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?";
      whereArgs = [cycle.startDateString, cycle.endDateString];
    } else {
      final now = DateTime.now();
      final targetYear = year ?? now.year;
      final targetMonth = month ?? now.month;
      final monthStr = '$targetYear-${targetMonth.toString().padLeft(2, '0')}';
      whereClause = "WHERE category_id IS NOT NULL AND type = 'income' AND SUBSTR(date, 1, 7) = ?";
      whereArgs = [monthStr];
    }

    final result = await db.rawQuery(
      'SELECT category_id, SUM(amount) as total FROM transactions '
      '$whereClause '
      'GROUP BY category_id',
      whereArgs,
    );

    final map = <int, double>{};
    for (final row in result) {
      final catId = row['category_id'] as int?;
      if (catId != null) {
        map[catId] = (row['total'] as num? ?? 0).toDouble();
      }
    }
    return map;
  }

  /// Gets total expense spending across all categories for a given salary cycle.
  Future<double> getTotalSpendingForSalaryCycle(SalaryCycle cycle) async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM transactions '
      "WHERE type = 'expense' AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?",
      [cycle.startDateString, cycle.endDateString],
    );
    return (result.first['total'] as num? ?? 0.0).toDouble();
  }

  // --- JSON EXPORT/IMPORT ---
  /// Exports all database tables to a JSON file.
  Future<String?> exportDatabaseAsJSON({
    String? destinationDirectory,
    String? fileName,
  }) async {
    try {
      final db = await instance.database;

      final accounts = await db.query('accounts');
      final categories = await db.query('categories');
      final transactions = await db.query('transactions');
      final goals = await db.query('goals');
      final lockedAllocations = await db.query('locked_allocations');
      final creditCards = await db.query('credit_cards');

      final jsonString = BackupCodec.encode(
        accounts: accounts.map(Map<String, dynamic>.from).toList(),
        categories: categories.map(Map<String, dynamic>.from).toList(),
        transactions: transactions.map(Map<String, dynamic>.from).toList(),
        goals: goals.map(Map<String, dynamic>.from).toList(),
        lockedAllocations: lockedAllocations
            .map(Map<String, dynamic>.from)
            .toList(),
        creditCards: creditCards.map(Map<String, dynamic>.from).toList(),
      );

      final targetDir =
          destinationDirectory ?? await getEffectiveBackupDirectory();
      final name = basename(fileName ?? 'cashflow_backup.json');

      final path = await saveBackupBytes(
        name,
        utf8.encode(jsonString),
        destinationDirectory: targetDir,
      );
      if (path != null) {
        await setLastBackupTimestamp(DateTime.now());
      }
      return path;
    } catch (e, stackTrace) {
      developer.log(
        'JSON export error',
        name: 'DatabaseHelper',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Imports database from a JSON file or in-memory string.
  Future<bool> importDatabaseFromJSON({
    List<int>? bytesForTesting,
    String? jsonContentForTesting,
  }) async {
    try {
      final String jsonString;
      if (jsonContentForTesting != null) {
        jsonString = jsonContentForTesting;
      } else {
        final bytes = bytesForTesting ?? await pickBackupBytes();
        if (bytes == null) return false;
        jsonString = utf8.decode(bytes);
      }
      final data = BackupCodec.decode(jsonString);
      final db = await instance.database;

      await db.transaction((txn) async {
        await txn.delete('locked_allocations');
        await txn.delete('transactions');
        await txn.delete('goals');
        await txn.delete('credit_cards');
        await txn.delete('categories');
        await txn.delete('accounts');

        for (final account in data['accounts'] as List<Map<String, dynamic>>) {
          await txn.insert('accounts', account);
        }
        if (data['credit_cards'] != null) {
          for (final cc in data['credit_cards'] as List<Map<String, dynamic>>) {
            await txn.insert('credit_cards', cc);
          }
        }
        for (final category
            in data['categories'] as List<Map<String, dynamic>>) {
          final catMap = Map<String, dynamic>.from(category);
          catMap['type'] ??= 'expense';
          await txn.insert('categories', catMap);
        }

        final incomeCats = await txn.rawQuery(
          "SELECT id FROM categories WHERE type = 'income'",
        );
        if (incomeCats.isEmpty) {
          const defaultIncome = [
            'Salary',
            'Freelance',
            'Investments',
            'Rental',
            'Gifts',
            'Other Income',
          ];
          for (final name in defaultIncome) {
            await txn.insert('categories', {
              'name': name,
              'monthly_budget': null,
              'type': 'income',
            });
          }
        }
        for (final goal in data['goals'] as List<Map<String, dynamic>>) {
          await txn.insert('goals', goal);
        }
        final transactions = data['transactions'] as List<Map<String, dynamic>>;
        fillLegacySyncIds(transactions);
        for (final transaction in transactions) {
          await txn.insert('transactions', transaction);
        }
        for (final lock
            in data['locked_allocations'] as List<Map<String, dynamic>>) {
          await txn.insert('locked_allocations', lock);
        }
        await _consolidateDuplicateGoalAllocations(txn);
      });

      notifyDataChanged();
      return true;
    } catch (e, stackTrace) {
      developer.log(
        'JSON import error',
        name: 'DatabaseHelper',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  String? _preSyncSnapshot;

  /// Saves an in-memory safety snapshot before performing any sync operations.
  Future<void> createPreSyncBackup() async {
    try {
      _preSyncSnapshot = await exportDatabaseToJSONString();
    } catch (e) {
      developer.log(
        'Failed to create pre-sync backup: $e',
        name: 'DatabaseHelper',
      );
    }
  }

  /// Restores the last pre-sync safety snapshot (Undo sync).
  Future<bool> restorePreSyncBackup() async {
    final snapshot = _preSyncSnapshot;
    if (snapshot == null) return false;
    final success = await importDatabaseFromJSON(
      jsonContentForTesting: snapshot,
    );
    if (success) {
      _preSyncSnapshot = null;
    }
    return success;
  }

  bool get hasPreSyncBackup => _preSyncSnapshot != null;

  /// Safely performs an additive union merge from a JSON string.
  /// Preserves existing local records and adds any missing accounts, categories, goals, and transactions.
  Future<Map<String, int>> mergeDatabaseFromJSON(String jsonString) async {
    await createPreSyncBackup();
    final data = BackupCodec.decode(jsonString);
    final db = await database;

    var addedAccounts = 0;
    var addedCategories = 0;
    var addedGoals = 0;
    var addedTransactions = 0;

    await db.transaction((txn) async {
      // 1. ACCOUNTS (Match by name)
      final existingAccounts = await txn.query('accounts');
      final accountIdMap = <int, int>{};
      final localAccountNames = <String, int>{};
      // Copied balances already include their transactions; never re-apply them.
      final newAccountIds = <int>{};
      for (final a in existingAccounts) {
        localAccountNames[(a['name'] as String).toLowerCase().trim()] =
            a['id'] as int;
      }

      for (final rawAcc in (data['accounts'] as List<Map<String, dynamic>>)) {
        final remoteId = rawAcc['id'] as int;
        final name = (rawAcc['name'] as String).trim();
        final lowerName = name.toLowerCase();

        if (localAccountNames.containsKey(lowerName)) {
          accountIdMap[remoteId] = localAccountNames[lowerName]!;
        } else {
          final insertMap = Map<String, dynamic>.from(rawAcc)..remove('id');
          final newId = await txn.insert('accounts', insertMap);
          accountIdMap[remoteId] = newId;
          localAccountNames[lowerName] = newId;
          newAccountIds.add(newId);
          addedAccounts++;
        }
      }

      // 2. CATEGORIES (Match by name & type)
      final existingCategories = await txn.query('categories');
      final categoryIdMap = <int, int>{};
      final localCategoryKeys = <String, int>{};
      for (final c in existingCategories) {
        final name = (c['name'] as String).toLowerCase().trim();
        final type = (c['type'] as String? ?? 'expense').toLowerCase().trim();
        localCategoryKeys['$name|$type'] = c['id'] as int;
      }

      for (final rawCat in (data['categories'] as List<Map<String, dynamic>>)) {
        final remoteId = rawCat['id'] as int;
        final name = (rawCat['name'] as String).trim();
        final type = (rawCat['type'] as String? ?? 'expense')
            .toLowerCase()
            .trim();
        final key = '${name.toLowerCase()}|$type';

        if (localCategoryKeys.containsKey(key)) {
          categoryIdMap[remoteId] = localCategoryKeys[key]!;
        } else {
          final insertMap = Map<String, dynamic>.from(rawCat)..remove('id');
          final newId = await txn.insert('categories', insertMap);
          categoryIdMap[remoteId] = newId;
          localCategoryKeys[key] = newId;
          addedCategories++;
        }
      }

      // 3. GOALS (Match by name)
      final existingGoals = await txn.query('goals');
      final goalIdMap = <int, int>{};
      final localGoalNames = <String, Map<String, dynamic>>{};
      for (final g in existingGoals) {
        localGoalNames[(g['name'] as String).toLowerCase().trim()] = g;
      }

      for (final rawGoal in (data['goals'] as List<Map<String, dynamic>>)) {
        final remoteId = rawGoal['id'] as int;
        final name = (rawGoal['name'] as String).trim();
        final lowerName = name.toLowerCase();

        if (localGoalNames.containsKey(lowerName)) {
          final existing = localGoalNames[lowerName]!;
          final localId = existing['id'] as int;
          goalIdMap[remoteId] = localId;

          final localSaved =
              (existing['current_saved'] as num?)?.toDouble() ?? 0.0;
          final remoteSaved =
              (rawGoal['current_saved'] as num?)?.toDouble() ?? 0.0;
          if (remoteSaved > localSaved) {
            await txn.update(
              'goals',
              {'current_saved': remoteSaved},
              where: 'id = ?',
              whereArgs: [localId],
            );
          }
        } else {
          final insertMap = Map<String, dynamic>.from(rawGoal)..remove('id');
          final newId = await txn.insert('goals', insertMap);
          goalIdMap[remoteId] = newId;
          localGoalNames[lowerName] = {...rawGoal, 'id': newId};
          addedGoals++;
        }
      }

      // Positive delta = money in (lowers a credit card's outstanding).
      // Unlike _adjustAccountBalance, never throws: synced history is already settled.
      Future<void> applyMergedDelta(int? accountId, double delta) async {
        if (accountId == null || newAccountIds.contains(accountId)) return;
        final acc = await txn.query(
          'accounts',
          columns: ['type'],
          where: 'id = ?',
          whereArgs: [accountId],
        );
        final isCc = acc.isNotEmpty && acc.first['type'] == 'Credit Card';
        await txn.rawUpdate(
          isCc
              ? 'UPDATE accounts SET balance = MAX(0.0, balance - ?) WHERE id = ?'
              : 'UPDATE accounts SET balance = balance + ? WHERE id = ?',
          [delta, accountId],
        );
      }

      // 4. TRANSACTIONS (Match by sync_id)
      final localTxKeys = (await txn.query(
        'transactions',
        columns: ['sync_id'],
      )).map((t) => t['sync_id']).toSet();
      final remoteTransactions =
          data['transactions'] as List<Map<String, dynamic>>;
      fillLegacySyncIds(remoteTransactions);

      for (final rawTx in remoteTransactions) {
        final key = rawTx['sync_id'];
        if (!localTxKeys.contains(key)) {
          final insertMap = Map<String, dynamic>.from(rawTx)..remove('id');

          final remoteAccId = insertMap['account_id'] as int?;
          if (remoteAccId != null && accountIdMap.containsKey(remoteAccId)) {
            insertMap['account_id'] = accountIdMap[remoteAccId];
          }

          final remoteDestId = insertMap['destination_account_id'] as int?;
          if (remoteDestId != null && accountIdMap.containsKey(remoteDestId)) {
            insertMap['destination_account_id'] = accountIdMap[remoteDestId];
          }

          final remoteCatId = insertMap['category_id'] as int?;
          if (remoteCatId != null && categoryIdMap.containsKey(remoteCatId)) {
            insertMap['category_id'] = categoryIdMap[remoteCatId];
          }

          final remoteGoalId = insertMap['goal_id'] as int?;
          if (remoteGoalId != null && goalIdMap.containsKey(remoteGoalId)) {
            insertMap['goal_id'] = goalIdMap[remoteGoalId];
          }

          await txn.insert('transactions', insertMap);
          localTxKeys.add(key);
          addedTransactions++;

          final amount = (insertMap['amount'] as num).toDouble();
          final accId = insertMap['account_id'] as int?;
          final destId = insertMap['destination_account_id'] as int?;
          switch (insertMap['type'] as String? ?? 'expense') {
            case 'expense':
            case 'goal_payment':
              await applyMergedDelta(accId, -amount);
            case 'income':
              await applyMergedDelta(accId, amount);
            case 'transfer':
            case 'cc_payment':
              await applyMergedDelta(accId, -amount);
              await applyMergedDelta(destId, amount);
          }
        }
      }

      await _consolidateDuplicateGoalAllocations(txn);
    });

    notifyDataChanged();
    return {
      'accounts': addedAccounts,
      'categories': addedCategories,
      'goals': addedGoals,
      'transactions': addedTransactions,
    };
  }

  // --- CSV EXPORT ---
  /// Exports transactions to a CSV file.
  Future<String?> exportTransactionsAsCSV({
    String? destinationDirectory,
    String? fileName,
  }) async {
    try {
      final transactions = await getTransactionHistory();

      final csv = BackupCodec.transactionsCsv(transactions);
      final targetDir =
          destinationDirectory ?? await getEffectiveBackupDirectory();
      final name = basename(fileName ?? 'cashflow_transactions.csv');

      return await saveBackupBytes(
        name,
        utf8.encode(csv),
        destinationDirectory: targetDir,
      );
    } catch (e, stackTrace) {
      developer.log(
        'CSV export error',
        name: 'DatabaseHelper',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  // --- ANALYTICS QUERIES ---
  /// Gets spending by category for current month or all-time.
  /// Returns a `Map<categoryName, totalAmount>`
  Future<Map<String, double>> getSpendingByCategory({
    bool currentMonthOnly = true,
  }) async {
    final db = await instance.database;

    String whereClause = "WHERE t.type = 'expense'";
    List<dynamic> whereArgs = [];
    if (currentMonthOnly) {
      final now = DateTime.now();
      final monthStr = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      whereClause = "WHERE t.type = 'expense' AND SUBSTR(t.date, 1, 7) = ?";
      whereArgs = [monthStr];
    }

    final result = await db.rawQuery('''
      SELECT c.name, SUM(t.amount) as total
      FROM transactions t
      JOIN categories c ON t.category_id = c.id
      $whereClause
      GROUP BY t.category_id
      ORDER BY total DESC
    ''', whereArgs.isNotEmpty ? whereArgs : null);

    final map = <String, double>{};
    for (var row in result) {
      map[row['name'] as String] = (row['total'] as num? ?? 0).toDouble();
    }
    return map;
  }

  /// Gets monthly spending totals for the last N months, optionally filtered by category.
  /// Returns a Map<"YYYY-MM", totalAmount>
  Future<Map<String, double>> getMonthlySpendings({
    int months = 12,
    int? categoryId,
  }) async {
    final db = await instance.database;

    final categoryClause = categoryId != null ? ' AND category_id = ?' : '';
    final whereArgs = categoryId != null ? [categoryId] : <Object>[];

    final result = await db.rawQuery('''
      SELECT 
        SUBSTR(date, 1, 7) as month,
        SUM(amount) as total
      FROM transactions
      WHERE type = 'expense' AND date >= datetime('now', '-$months months')$categoryClause
      GROUP BY month
      ORDER BY month ASC
    ''', whereArgs);

    final map = <String, double>{};
    for (var row in result) {
      map[row['month'] as String] = (row['total'] as num? ?? 0).toDouble();
    }
    return map;
  }

  /// Gets spending by category for a specific month.
  /// Month format: "YYYY-MM"
  Future<Map<String, double>> getSpendingByCategoryForMonth(
    String month,
  ) async {
    final db = await instance.database;

    final result = await db.rawQuery(
      '''
      SELECT c.name, SUM(t.amount) as total
      FROM transactions t
      JOIN categories c ON t.category_id = c.id
      WHERE SUBSTR(t.date, 1, 7) = ? AND t.type = 'expense'
      GROUP BY t.category_id
      ORDER BY total DESC
    ''',
      [month],
    );

    final map = <String, double>{};
    for (var row in result) {
      map[row['name'] as String] = (row['total'] as num? ?? 0).toDouble();
    }
    return map;
  }

  Future<Map<String, double>> getSpendingByCategoryForDateRange({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await instance.database;
    final result = await db.rawQuery(
      '''
      SELECT c.name, SUM(t.amount) as total
      FROM transactions t
      JOIN categories c ON t.category_id = c.id
      WHERE t.type = 'expense' AND t.date >= ? AND t.date < ?
      GROUP BY t.category_id
      ORDER BY total DESC
    ''',
      [
        startDate.toIso8601String(),
        endDate.add(const Duration(days: 1)).toIso8601String(),
      ],
    );

    return {
      for (final row in result)
        row['name'] as String: (row['total'] as num? ?? 0).toDouble(),
    };
  }

  /// Gets total spending for a specific month.
  Future<double> getTotalSpendingForMonth(String month) async {
    final db = await instance.database;

    final result = await db.rawQuery(
      '''
      SELECT SUM(amount) as total
      FROM transactions
      WHERE SUBSTR(date, 1, 7) = ? AND type = 'expense'
    ''',
      [month],
    );

    return (result.first['total'] as num? ?? 0).toDouble();
  }

  // --- YEAR-TO-DATE (YTD) ANALYTICS ---

  /// Computes cumulative expense spending from Jan 1 of [year] through current date.
  Future<double> getYtdSpending({int? year}) async {
    final db = await instance.database;
    final targetYear = year ?? DateTime.now().year;
    final yearPrefix = '$targetYear-';

    final result = await db.rawQuery(
      'SELECT SUM(amount) as total FROM transactions '
      "WHERE type = 'expense' AND SUBSTR(date, 1, 5) = ?",
      [yearPrefix],
    );
    return (result.first['total'] as num? ?? 0.0).toDouble();
  }

  /// Returns cumulative spending by category for the full year to date.
  Future<Map<String, double>> getYtdSpendingByCategory({int? year}) async {
    final db = await instance.database;
    final targetYear = year ?? DateTime.now().year;
    final yearPrefix = '$targetYear-';

    final result = await db.rawQuery(
      '''
      SELECT c.name, SUM(t.amount) as total
      FROM transactions t
      JOIN categories c ON t.category_id = c.id
      WHERE t.type = 'expense' AND SUBSTR(t.date, 1, 5) = ?
      GROUP BY t.category_id
      ORDER BY total DESC
    ''',
      [yearPrefix],
    );

    return {
      for (final row in result)
        row['name'] as String: (row['total'] as num? ?? 0.0).toDouble(),
    };
  }

  /// Gets month-by-month spending for the given year (Jan through Dec), optionally filtered by category.
  Future<Map<String, double>> getYtdMonthlySpendings({
    int? year,
    int? categoryId,
  }) async {
    final db = await instance.database;
    final targetYear = year ?? DateTime.now().year;
    final yearPrefix = '$targetYear-';

    final categoryClause = categoryId != null ? ' AND category_id = ?' : '';
    final whereArgs = categoryId != null
        ? [yearPrefix, categoryId]
        : [yearPrefix];

    final result = await db.rawQuery('''
      SELECT 
        SUBSTR(date, 1, 7) as month,
        SUM(amount) as total
      FROM transactions
      WHERE type = 'expense' AND SUBSTR(date, 1, 5) = ?$categoryClause
      GROUP BY month
      ORDER BY month ASC
    ''', whereArgs);

    final map = <String, double>{};
    for (var row in result) {
      map[row['month'] as String] = (row['total'] as num? ?? 0.0).toDouble();
    }
    return map;
  }

  /// Computes cumulative Inflow (income), Outflow (expenses), Net Savings, and Savings Rate for the year to date.
  Future<Map<String, double>> getYtdCashflowSummary({int? year}) async {
    final db = await instance.database;
    final targetYear = year ?? DateTime.now().year;
    final yearPrefix = '$targetYear-';

    final incomeResult = await db.rawQuery(
      "SELECT SUM(amount) as total FROM transactions WHERE type = 'income' AND SUBSTR(date, 1, 5) = ?",
      [yearPrefix],
    );
    final expenseResult = await db.rawQuery(
      "SELECT SUM(amount) as total FROM transactions WHERE type = 'expense' AND SUBSTR(date, 1, 5) = ?",
      [yearPrefix],
    );

    final totalIncome = (incomeResult.first['total'] as num? ?? 0.0).toDouble();
    final totalExpense = (expenseResult.first['total'] as num? ?? 0.0)
        .toDouble();
    final netSavings = totalIncome - totalExpense;
    final savingsRate = totalIncome > 0
        ? (netSavings / totalIncome) * 100.0
        : 0.0;

    return {
      'inflow': totalIncome,
      'outflow': totalExpense,
      'netSavings': netSavings,
      'income': totalIncome,
      'expense': totalExpense,
      'net': netSavings,
      'savingsRate': savingsRate,
    };
  }

  // --- APP SETTINGS OPERATIONS ---

  /// Retrieves a persisted string setting by key.
  Future<String?> getSetting(String key, {String? defaultValue}) async {
    final db = await instance.database;
    final result = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return result.first['value'] as String;
    }
    return defaultValue;
  }

  /// Persists a string setting by key using upsert semantics.
  Future<void> setSetting(String key, String value) async {
    final db = await instance.database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Retrieves dashboard privacy mode (defaults to false).
  Future<bool> getPrivacyMode() async {
    final val = await getSetting(
      'dashboard_privacy_mode',
      defaultValue: 'false',
    );
    return val == 'true';
  }

  /// Persists dashboard privacy mode.
  Future<void> setPrivacyMode(bool isPrivate) async {
    await setSetting('dashboard_privacy_mode', isPrivate ? 'true' : 'false');
  }

  /// Retrieves configured startup privacy mode preference (defaults to false).
  Future<bool> getStartInPrivacyMode() async {
    final val = await getSetting(
      'start_in_privacy_mode',
      defaultValue: 'false',
    );
    return val == 'true';
  }

  /// Persists configured startup privacy mode preference.
  Future<void> setStartInPrivacyMode(bool enabled) async {
    await setSetting('start_in_privacy_mode', enabled ? 'true' : 'false');
    notifyDataChanged();
  }

  /// Retrieves SMS SLM preference (defaults to true).
  Future<bool> getSmsUseSlm() async {
    final val = await getSetting('sms_use_slm', defaultValue: 'true');
    return val == 'true';
  }

  /// Persists SMS SLM preference.
  Future<void> setSmsUseSlm(bool enabled) async {
    await setSetting('sms_use_slm', enabled ? 'true' : 'false');
    notifyDataChanged();
  }

  /// Synchronizes runtime dashboard privacy mode on application startup
  /// according to the startup privacy mode preference.
  Future<void> initStartupPrivacyMode() async {
    final startInPrivacy = await getStartInPrivacyMode();
    await setPrivacyMode(startInPrivacy);
  }

  /// Retrieves configured salary / income payday of the month (1-31, defaults to 1).
  Future<int> getSalaryDay() async {
    final val = await getSetting('salary_day', defaultValue: '1');
    final parsed = int.tryParse(val ?? '1') ?? 1;
    return parsed.clamp(1, 31);
  }

  /// Persists configured salary / income payday of the month.
  Future<void> setSalaryDay(int day) async {
    final clamped = day.clamp(1, 31);
    await setSetting('salary_day', clamped.toString());
    notifyDataChanged();
  }

  /// Retrieves timestamp string (ISO-8601) of last successful backup export.
  Future<String?> getLastBackupTimestamp() async {
    return getSetting('last_backup_timestamp');
  }

  /// Persists timestamp of last successful backup export.
  Future<void> setLastBackupTimestamp(DateTime timestamp) async {
    await setSetting('last_backup_timestamp', timestamp.toIso8601String());
    notifyDataChanged();
  }

  /// Retrieves configured custom backup directory, or null if using system default.
  Future<String?> getCustomBackupPath() async {
    return getSetting('custom_backup_path');
  }

  /// Persists or clears configured custom backup directory.
  Future<void> setCustomBackupPath(String? path) async {
    if (path == null || path.trim().isEmpty) {
      final db = await instance.database;
      await db.delete(
        'app_settings',
        where: 'key = ?',
        whereArgs: ['custom_backup_path'],
      );
    } else {
      await setSetting('custom_backup_path', path.trim());
    }
    notifyDataChanged();
  }

  /// Retrieves the default backup directory for this platform.
  Future<String> getDefaultBackupDirectory() async {
    if (!kIsWeb && DatabaseIoHelper.isFlutterTest) {
      try {
        return await getDatabasesPath();
      } catch (_) {
        return DatabaseIoHelper.systemTempPath;
      }
    }
    try {
      final documentsDir = await getApplicationDocumentsDirectory();
      return documentsDir.path;
    } catch (_) {
      try {
        return await getDatabasesPath();
      } catch (_) {
        return DatabaseIoHelper.systemTempPath;
      }
    }
  }

  /// Retrieves effective backup directory (custom if set, otherwise default).
  Future<String> getEffectiveBackupDirectory() async {
    final custom = await getCustomBackupPath();
    if (custom != null && custom.trim().isNotEmpty) {
      return custom.trim();
    }
    return getDefaultBackupDirectory();
  }

  /// Retrieves configured preference for downloading Voice AI models over Wi-Fi only (defaults to true).
  Future<bool> getVoiceModelsWifiOnly() async {
    final val = await getSetting(
      'voice_models_wifi_only',
      defaultValue: 'true',
    );
    return val != 'false';
  }

  /// Persists configured preference for downloading Voice AI models over Wi-Fi only.
  Future<void> setVoiceModelsWifiOnly(bool wifiOnly) async {
    await setSetting('voice_models_wifi_only', wifiOnly ? 'true' : 'false');
    notifyDataChanged();
  }

  // --- WALKTHROUGH & DEMO MODE ---

  /// Checks if the user has completed or skipped the first-install walkthrough.
  Future<bool> getWalkthroughCompleted() async {
    final val = await getSetting(
      'walkthrough_completed',
      defaultValue: 'false',
    );
    return val == 'true';
  }

  /// Records completion or dismissal of the app walkthrough.
  Future<void> setWalkthroughCompleted({bool completed = true}) async {
    await setSetting('walkthrough_completed', completed ? 'true' : 'false');
  }

  /// Exports all core database tables to a JSON backup string without writing to a file.
  Future<String> exportDatabaseToJSONString() async {
    final db = await database;
    final accounts = await db.query('accounts');
    final categories = await db.query('categories');
    final transactions = await db.query('transactions');
    final goals = await db.query('goals');
    final lockedAllocations = await db.query('locked_allocations');
    final creditCards = await db.query('credit_cards');

    return BackupCodec.encode(
      accounts: accounts.map(Map<String, dynamic>.from).toList(),
      categories: categories.map(Map<String, dynamic>.from).toList(),
      transactions: transactions.map(Map<String, dynamic>.from).toList(),
      goals: goals.map(Map<String, dynamic>.from).toList(),
      lockedAllocations: lockedAllocations
          .map(Map<String, dynamic>.from)
          .toList(),
      creditCards: creditCards.map(Map<String, dynamic>.from).toList(),
    );
  }

  /// Enters walkthrough demo mode by snapshotting current user database
  /// and loading full sample data for interactive tour guidance.
  Future<void> enterWalkthroughDemoMode() async {
    if (_isWalkthroughDemoMode) return;

    final jsonSnapshot = await exportDatabaseToJSONString();
    try {
      final dbPath = await getDatabasesPath();
      DatabaseIoHelper.writeWalkthroughSnapshot(dbPath, jsonSnapshot);
    } catch (_) {}
    _walkthroughSnapshot = jsonSnapshot;

    _isWalkthroughDemoMode = true;
    walkthroughDemoModeNotifier.value = true;
    await seedSampleData();
    notifyDataChanged();
  }

  /// Exits walkthrough demo mode by safely restoring the user's snapshot database.
  Future<void> exitWalkthroughDemoMode() async {
    if (!_isWalkthroughDemoMode) return;

    try {
      String? jsonToRestore = _walkthroughSnapshot;
      if (jsonToRestore == null) {
        try {
          final dbPath = await getDatabasesPath();
          jsonToRestore = DatabaseIoHelper.readWalkthroughSnapshot(dbPath);
        } catch (_) {}
      }

      if (jsonToRestore != null) {
        await importDatabaseFromJSON(jsonContentForTesting: jsonToRestore);
      } else {
        await clearAllTables();
        await seedDatabase();
      }

      try {
        final dbPath = await getDatabasesPath();
        DatabaseIoHelper.deleteWalkthroughSnapshot(dbPath);
      } catch (_) {}
    } finally {
      _walkthroughSnapshot = null;
      _isWalkthroughDemoMode = false;
      walkthroughDemoModeNotifier.value = false;
      notifyDataChanged();
    }
  }

  /// Automatically recovers from an interrupted demo mode (e.g. app killed mid-tour).
  Future<void> recoverWalkthroughDemoModeIfNeeded() async {
    try {
      final dbPath = await getDatabasesPath();
      final json = DatabaseIoHelper.readWalkthroughSnapshot(dbPath);
      if (json != null) {
        await importDatabaseFromJSON(jsonContentForTesting: json);
        try {
          DatabaseIoHelper.deleteWalkthroughSnapshot(dbPath);
        } catch (_) {}
        _walkthroughSnapshot = null;
        _isWalkthroughDemoMode = false;
        walkthroughDemoModeNotifier.value = false;
        notifyDataChanged();
      }
    } catch (_) {}
  }

  // --- TRACKED SMS MESSAGES (DEDUPLICATION & STAGING) ---

  Future<int> insertTrackedSmsMessage(TrackedSmsMessage message) async {
    final db = await instance.database;
    final res = await db.insert(
      'tracked_sms_messages',
      message.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    notifyDataChanged();
    return res;
  }

  Future<TrackedSmsMessage?> readTrackedSmsMessage(String id) async {
    final db = await instance.database;
    final res = await db.query(
      'tracked_sms_messages',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (res.isNotEmpty) {
      return TrackedSmsMessage.fromMap(res.first);
    }
    return null;
  }

  Future<List<TrackedSmsMessage>> readPendingTrackedSmsMessages() async {
    final db = await instance.database;
    final res = await db.query(
      'tracked_sms_messages',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'received_at DESC',
    );
    return res.map(TrackedSmsMessage.fromMap).toList();
  }

  Future<List<TrackedSmsMessage>> readAllTrackedSmsMessages({
    int limit = 100,
  }) async {
    final db = await instance.database;
    final res = await db.query(
      'tracked_sms_messages',
      orderBy: 'received_at DESC',
      limit: limit,
    );
    return res.map(TrackedSmsMessage.fromMap).toList();
  }

  Future<int> updateTrackedSmsStatus(String id, TrackedSmsStatus status) async {
    final db = await instance.database;
    final res = await db.update(
      'tracked_sms_messages',
      {'status': status.name},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> updateTrackedSmsDraft(String id, DraftTransaction draft) async {
    final db = await instance.database;
    final res = await db.update(
      'tracked_sms_messages',
      {'draft_json': jsonEncode(draft.toMap())},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyDataChanged();
    return res;
  }

  Future<int> deleteTrackedSmsMessage(String id) async {
    final db = await instance.database;
    final res = await db.delete(
      'tracked_sms_messages',
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyDataChanged();
    return res;
  }
}
