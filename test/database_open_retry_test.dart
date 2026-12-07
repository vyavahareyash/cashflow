import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cashflow/services/database_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await DatabaseHelper.instance.close();
    DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);
  });

  test('a failed open is retried on the next access, then shared', () async {
    final helper = DatabaseHelper.instance;
    await helper.close();

    // A directory cannot be opened as a SQLite file, so this open fails.
    final dir = await Directory.systemTemp.createTemp('cashflow_open_fail');
    addTearDown(() => dir.delete(recursive: true));
    DatabaseHelper.setTestDatabaseName(dir.path);
    await expectLater(helper.database, throwsA(anything));

    DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);
    final first = await helper.database;
    expect(first.isOpen, isTrue);

    final results = await Future.wait([helper.database, helper.database]);
    expect(results.every((db) => identical(db, first)), isTrue);
  });
}
