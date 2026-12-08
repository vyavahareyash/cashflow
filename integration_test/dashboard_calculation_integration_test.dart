import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:cashflow/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'dashboard calculation, balance display, and refresh integration test',
    (tester) async {
      await app.main();
      await tester.pumpAndSettle();

      // 1. Verify Cashflow App Bar & Dashboard Title
      expect(find.text('Cashflow'), findsOneWidget);

      // 2. Verify Hero Balance Card & Formula Structure
      expect(find.text('Safe-to-spend'), findsOneWidget);
      expect(find.text('In your accounts'), findsOneWidget);
      expect(find.text('Locked for goals'), findsOneWidget);
      expect(find.text('Budget cap this cycle'), findsOneWidget);

      // 3. Verify Budget Pace & Section Headers
      expect(find.text('Spent so far'), findsOneWidget);
      expect(find.text('Sinking funds & goals'), findsOneWidget);

      final dashboardScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Recent activity'), 200.0);
      expect(find.text('Recent activity'), findsOneWidget);

      // Scroll back to top for pull-to-refresh
      await tester.scrollUntilVisible(find.text('Safe-to-spend'), -200.0);
      expect(find.text('Safe-to-spend'), findsOneWidget);

      // 4. Test Dashboard Pull-To-Refresh Trigger
      await tester.drag(dashboardScrollable, const Offset(0, 300));
      await tester.pumpAndSettle();

      // Verify still intact after pull-to-refresh
      expect(find.text('Safe-to-spend'), findsOneWidget);

      // 5. Navigate to Settings & Data screen
      final settingsButton = find.byTooltip('Settings');
      expect(settingsButton, findsOneWidget);
      await tester.tap(settingsButton);
      await tester.pumpAndSettle();

      // Verify Settings & Data components
      expect(find.text('Settings & data'), findsOneWidget);
      expect(find.text('Backup status'), findsOneWidget);
      expect(find.text('Export as JSON'), findsOneWidget);
      expect(find.text('Import from JSON'), findsOneWidget);

      // Return to Dashboard
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Cashflow'), findsOneWidget);
      expect(find.text('Safe-to-spend'), findsOneWidget);
    },
  );
}
