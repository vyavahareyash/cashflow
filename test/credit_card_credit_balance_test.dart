import 'package:cashflow/models/account_model.dart';
import 'package:cashflow/models/credit_card_model.dart';
import 'package:cashflow/models/transaction_model.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// #184: a card balance may go below zero (the card holds a credit), so
// edit = reverse + re-apply never invents debt or re-reserves bank funds.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactoryFfi;
  DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);

  final db = DatabaseHelper.instance;
  late int bankId;
  late int ccAccId;

  setUp(() async {
    await db.close();
    bankId = await db.createAccount(
      Account(name: 'Bank', balance: 10000.0, type: 'Bank'),
    );
    ccAccId = await db.createAccount(
      Account(name: 'Card', balance: 0.0, type: 'Credit Card'),
    );
    await db.createCreditCard(
      CreditCard(
        accountId: ccAccId,
        creditLimit: 50000.0,
        statementDay: 1,
        dueDay: 20,
        defaultLockAccountId: bankId,
        autoLock: true,
      ),
    );
  });

  tearDown(db.close);

  Future<double> cardBalance() async =>
      (await db.readAllAccounts()).firstWhere((a) => a.id == ccAccId).balance;

  test('editing the note of a paid-off card expense keeps the card at 0 and '
      'reserved funds unchanged', () async {
    final txId = await db.createTransaction(
      TransactionModel(
        accountId: ccAccId,
        amount: 1000.0,
        date: '2026-12-01T10:00:00',
        note: 'Groceries',
      ),
    );
    await db.payCreditCardBill(
      ccAccountId: ccAccId,
      bankAccountId: bankId,
      amount: 1000.0,
    );
    expect(await cardBalance(), 0.0);
    final lockedBefore = await db.getTotalLockedAmount();
    final usableBefore = await db.calculateUsableBalance();

    await db.updateTransaction(
      id: txId,
      amount: 1000.0,
      date: '2026-12-01T10:00:00',
      accountId: ccAccId,
      note: 'Weekly groceries',
    );

    expect(await cardBalance(), 0.0);
    expect(await db.getTotalLockedAmount(), lockedBefore);
    expect(await db.calculateUsableBalance(), usableBefore);
  });

  test(
    'a refund on a card that owes nothing, then deleted, leaves it at 0',
    () async {
      final refundId = await db.createTransaction(
        TransactionModel(
          accountId: ccAccId,
          amount: 500.0,
          date: '2026-12-01T10:00:00',
          note: 'Refund',
          type: 'income',
        ),
      );
      expect(await cardBalance(), -500.0);
      expect(await db.getTotalCreditCardOutstanding(), 0.0);

      await db.deleteTransaction(refundId);

      expect(await cardBalance(), 0.0);
    },
  );

  test('a card credit does not offset another card\'s debt in the '
      'outstanding total', () async {
    final otherCc = await db.createAccount(
      Account(name: 'Card 2', balance: 0.0, type: 'Credit Card'),
    );
    await db.createTransaction(
      TransactionModel(
        accountId: ccAccId,
        amount: 300.0,
        date: '2026-12-01T10:00:00',
        note: 'Refund',
        type: 'income',
      ),
    );
    await db.createTransaction(
      TransactionModel(
        accountId: otherCc,
        amount: 700.0,
        date: '2026-12-01T10:00:00',
        note: 'Fuel',
      ),
    );

    expect(await db.getTotalCreditCardOutstanding(), 700.0);
  });
}
