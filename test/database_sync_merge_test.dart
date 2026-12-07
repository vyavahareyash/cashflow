import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:cashflow/services/backup_codec.dart';
import 'package:cashflow/models/account_model.dart';
import 'package:cashflow/models/category_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactoryFfi;
  DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);

  setUp(() async {
    await DatabaseHelper.instance.resetDatabase();
    // resetDatabase does not drop the shared in-memory database.
    await DatabaseHelper.instance.clearAllTables();
  });

  tearDown(() async {
    await DatabaseHelper.instance.resetDatabase();
  });

  group('Database Sync Merge & Rollback Tests', () {
    test('mergeDatabaseFromJSON performs additive union without deleting local records', () async {
      final db = DatabaseHelper.instance;

      // 1. Create a local account, category, and transaction
      final accId = await db.createAccount(
        Account(name: 'Local Checking', balance: 500.0, type: 'Bank'),
      );
      final catId = await db.createCategory(
        Category(name: 'General', monthlyBudget: 200.0),
      );
      await db.createExpenseTransaction(
        accountId: accId,
        amount: 25.0,
        date: '2026-10-01',
        categoryId: catId,
        note: 'Coffee on Desktop',
      );

      final initialAccounts = await db.readAllAccounts();
      final initialTx = await db.getTransactionHistory();
      expect(initialAccounts.length, equals(1));
      expect(initialTx.length, equals(1));

      // 2. Prepare remote payload from "Mobile" device with another account & transaction
      final remoteJson = BackupCodec.encode(
        accounts: [
          {
            'id': 1,
            'name': 'Mobile Savings',
            'type': 'Bank',
            'balance': 1000.0,
          },
        ],
        categories: [
          {
            'id': 1,
            'name': 'Groceries',
            'type': 'expense',
            'monthly_budget': 300.0,
          },
        ],
        goals: [],
        transactions: [
          {
            'account_id': 1,
            'amount': 80.0,
            'date': '2026-10-02',
            'type': 'expense',
            'note': 'Groceries on Phone',
            'category_id': 1,
          },
        ],
        lockedAllocations: [],
      );

      // 3. Execute safe additive merge
      final results = await db.mergeDatabaseFromJSON(remoteJson);

      expect(results['accounts'], equals(1));
      expect(results['transactions'], equals(1));

      // 4. Verify both local and remote exist together (1 + 1 = 2)
      final mergedAccounts = await db.readAllAccounts();
      final mergedTx = await db.getTransactionHistory();
      expect(mergedAccounts.length, equals(2));
      expect(mergedTx.length, equals(2));

      // 4b. The copied balance already includes the remote transaction (#176)
      final mobileSavings = mergedAccounts.firstWhere(
        (a) => a.name == 'Mobile Savings',
      );
      expect(mobileSavings.balance, equals(1000.0));

      // 5. Test rollback undo
      expect(db.hasPreSyncBackup, isTrue);
      final restored = await db.restorePreSyncBackup();
      expect(restored, isTrue);

      // Verify restored back to 1 account and 1 transaction
      final restoredAccounts = await db.readAllAccounts();
      final restoredTx = await db.getTransactionHistory();
      expect(restoredAccounts.length, equals(1));
      expect(restoredTx.length, equals(1));
      expect(restoredTx.first['note'], equals('Coffee on Desktop'));
    });

    test('first sync of an account with past income gives the same balance on both devices (#176)', () async {
      final db = DatabaseHelper.instance;
      final remoteJson = BackupCodec.encode(
        accounts: [
          {'id': 1, 'name': 'HDFC', 'type': 'Bank', 'balance': 1000.0},
        ],
        categories: [],
        goals: [],
        transactions: [
          {
            'account_id': 1,
            'amount': 1000.0,
            'date': '2026-10-01',
            'type': 'income',
            'note': 'Salary',
          },
        ],
        lockedAllocations: [],
      );

      await db.mergeDatabaseFromJSON(remoteJson);

      final hdfc = (await db.readAllAccounts()).firstWhere(
        (a) => a.name == 'HDFC',
      );
      expect(hdfc.balance, equals(1000.0));
    });

    test('synced credit-card bill payment lowers bank balance and card outstanding (#176)', () async {
      final db = DatabaseHelper.instance;
      await db.createAccount(
        Account(name: 'Bank', balance: 5000.0, type: 'Bank'),
      );
      await db.createAccount(
        Account(name: 'Card', balance: 2000.0, type: 'Credit Card'),
      );
      final remoteJson = BackupCodec.encode(
        accounts: [
          {'id': 7, 'name': 'Bank', 'type': 'Bank', 'balance': 4500.0},
          {'id': 8, 'name': 'Card', 'type': 'Credit Card', 'balance': 1500.0},
        ],
        categories: [],
        goals: [],
        transactions: [
          {
            'account_id': 7,
            'destination_account_id': 8,
            'amount': 500.0,
            'date': '2026-10-05',
            'type': 'cc_payment',
            'note': 'Credit Card Bill Payment',
          },
        ],
        lockedAllocations: [],
      );

      await db.mergeDatabaseFromJSON(remoteJson);

      final accounts = await db.readAllAccounts();
      expect(accounts.firstWhere((a) => a.name == 'Bank').balance, 4500.0);
      expect(accounts.firstWhere((a) => a.name == 'Card').balance, 1500.0);
    });

    test('a second peer account merged by name into a new one still lands its transactions', () async {
      final db = DatabaseHelper.instance;
      final remoteJson = BackupCodec.encode(
        accounts: [
          {'id': 1, 'name': 'Cash', 'type': 'Cash', 'balance': 1000.0},
          {'id': 2, 'name': 'cash ', 'type': 'Cash', 'balance': 500.0},
        ],
        categories: [],
        goals: [],
        transactions: [
          {
            'account_id': 2,
            'amount': 500.0,
            'date': '2026-10-01',
            'type': 'income',
            'note': 'Gift',
          },
        ],
        lockedAllocations: [],
      );

      await db.mergeDatabaseFromJSON(remoteJson);

      // 'Cash' copied 1,000; 'cash ' merged into it, so its income applies.
      expect((await db.readAllAccounts()).single.balance, 1500.0);
    });

    test('two identical same-day transactions both reach this device, and re-sync adds none (#177)', () async {
      final db = DatabaseHelper.instance;
      await db.createAccount(
        Account(name: 'Wallet', balance: 1000.0, type: 'Cash'),
      );
      Map<String, dynamic> metro(String syncId) => {
        'sync_id': syncId,
        'account_id': 1,
        'amount': 40.0,
        'date': '2026-10-03',
        'type': 'expense',
        'note': 'Metro',
      };
      final remoteJson = BackupCodec.encode(
        accounts: [
          {'id': 1, 'name': 'Wallet', 'type': 'Cash', 'balance': 920.0},
        ],
        categories: [],
        goals: [],
        transactions: [metro('ride-a'), metro('ride-b')],
        lockedAllocations: [],
      );

      final first = await db.mergeDatabaseFromJSON(remoteJson);
      expect(first['transactions'], 2);
      expect(await db.getTransactionHistory(), hasLength(2));

      final second = await db.mergeDatabaseFromJSON(remoteJson);
      expect(second['transactions'], 0);
      expect(await db.getTransactionHistory(), hasLength(2));
      final wallet = (await db.readAllAccounts()).single;
      expect(wallet.balance, 920.0);
    });

    test('merging this device\'s own export adds nothing, even with same-day duplicates (#177)', () async {
      final db = DatabaseHelper.instance;
      final accId = await db.createAccount(
        Account(name: 'Wallet', balance: 1000.0, type: 'Cash'),
      );
      final catId = await db.createCategory(Category(name: 'Travel'));
      for (var i = 0; i < 2; i++) {
        await db.createExpenseTransaction(
          accountId: accId,
          categoryId: catId,
          amount: 40.0,
          date: '2026-10-03',
          note: 'Metro',
        );
      }
      final export = await db.exportDatabaseToJSONString();

      final result = await db.mergeDatabaseFromJSON(export);

      expect(result['transactions'], 0);
      expect(await db.getTransactionHistory(), hasLength(2));
      expect((await db.readAllAccounts()).single.balance, 920.0);
    });

    test('a backup made before transaction identities still imports and re-syncs cleanly (#177)', () async {
      final db = DatabaseHelper.instance;
      Map<String, dynamic> metro() => {
        'account_id': 1,
        'amount': 40.0,
        'date': '2026-10-03',
        'type': 'expense',
        'note': 'Metro',
      };
      final legacyJson = BackupCodec.encode(
        accounts: [
          {'id': 1, 'name': 'Wallet', 'type': 'Cash', 'balance': 920.0},
        ],
        categories: [],
        goals: [],
        transactions: [metro(), metro()],
        lockedAllocations: [],
      );

      expect(
        await db.importDatabaseFromJSON(jsonContentForTesting: legacyJson),
        isTrue,
      );
      expect(await db.getTransactionHistory(), hasLength(2));

      final result = await db.mergeDatabaseFromJSON(legacyJson);
      expect(result['transactions'], 0);
      expect(await db.getTransactionHistory(), hasLength(2));
    });
  });
}
