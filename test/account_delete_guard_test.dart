import 'package:cashflow/models/account_model.dart';
import 'package:cashflow/models/credit_card_model.dart';
import 'package:cashflow/screens/accounts_screen.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactoryFfi;
  DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);

  setUp(() async => DatabaseHelper.instance.close());
  tearDown(() async => DatabaseHelper.instance.close());

  Future<bool> openAndDelete(WidgetTester tester, Account account) async {
    var deleted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => EditAccountDialog(
                  account: account,
                  onAccountDeleted: () => deleted = true,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();

    expect(find.textContaining('remain in ledger'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    // Each awaited DB call needs real time, then a pump to resume the handler.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    return deleted;
  }

  testWidgets('refuses to delete an account that has transactions', (
    tester,
  ) async {
    late Account account;
    await tester.runAsync(() async {
      final db = DatabaseHelper.instance;
      final sourceId = await db.createAccount(
        Account(name: 'Checking', balance: 100, type: 'Bank'),
      );
      final destId = await db.createAccount(
        Account(name: 'Savings', balance: 0, type: 'Bank'),
      );
      await db.createTransferTransaction(
        sourceAccountId: sourceId,
        destinationAccountId: destId,
        amount: 40,
        date: '2026-09-08',
      );
      account = (await db.readAllAccounts()).firstWhere(
        (a) => a.id == sourceId,
      );
    });

    final deleted = await openAndDelete(tester, account);

    expect(find.text("Can't delete account"), findsOneWidget);
    expect(find.textContaining('has transactions'), findsOneWidget);
    expect(find.text('Delete account?'), findsNothing);
    expect(deleted, isFalse);
    await tester.runAsync(() async {
      final accounts = await DatabaseHelper.instance.readAllAccounts();
      expect(accounts.any((a) => a.id == account.id), isTrue);
    });
  });

  testWidgets("explains that a card's default lock account can't be deleted", (
    tester,
  ) async {
    late Account account;
    await tester.runAsync(() async {
      final db = DatabaseHelper.instance;
      final bankId = await db.createAccount(
        Account(name: 'Savings', balance: 0, type: 'Bank'),
      );
      final cardAccId = await db.createAccount(
        Account(name: 'HDFC Card', balance: 0, type: 'Credit Card'),
      );
      await db.createCreditCard(
        CreditCard(
          accountId: cardAccId,
          creditLimit: 50000,
          statementDay: 1,
          dueDay: 20,
          defaultLockAccountId: bankId,
        ),
      );
      account = (await db.readAllAccounts()).firstWhere((a) => a.id == bankId);
    });

    final deleted = await openAndDelete(tester, account);

    expect(find.text("Can't delete account"), findsOneWidget);
    expect(
      find.textContaining('default account to lock funds for "HDFC Card"'),
      findsOneWidget,
    );
    expect(find.textContaining('has transactions'), findsNothing);
    expect(deleted, isFalse);
  });

  testWidgets('deletes an account with no transactions', (tester) async {
    late Account account;
    await tester.runAsync(() async {
      final db = DatabaseHelper.instance;
      final id = await db.createAccount(
        Account(name: 'Unused', balance: 0, type: 'Bank'),
      );
      account = (await db.readAllAccounts()).firstWhere((a) => a.id == id);
    });

    final deleted = await openAndDelete(tester, account);

    expect(find.text("Can't delete account"), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(deleted, isTrue);
    await tester.runAsync(() async {
      final accounts = await DatabaseHelper.instance.readAllAccounts();
      expect(accounts.any((a) => a.id == account.id), isFalse);
    });
  });
}
