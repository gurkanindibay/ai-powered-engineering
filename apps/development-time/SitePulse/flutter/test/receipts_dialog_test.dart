@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/receipt_dialogs.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

AccountTransactionItem _paid(String id, String title, String? receiptNumber) =>
    AccountTransactionItem(
      id: id,
      title: title,
      subtitle: 'Eylül 2026',
      amount: Decimal.parse('1400.00'),
      date: '15.09.2026',
      isCredit: true,
      receiptNumber: receiptNumber,
    );

void main() {
  // covers: SC-09-04-08
  testWidgets(
    'Dekontlar lists payments with a receipt and leaves out advance offsets',
    (tester) async {
      final controller = DashboardController(startAuthenticated: true)
        ..setAccountTransactionsForTesting([
          _paid('TAH-2026-000001', 'Kart ile Aidat Ödemesi', 'TAH-2026-000001'),
          _paid('TXN-ADV-OFFSET-b-1', 'Avans ile Aidat Tahsili', null),
        ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReceiptsDialog(context, controller),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Kart ile Aidat Ödemesi'), findsOneWidget);
      expect(find.text('Avans ile Aidat Tahsili'), findsNothing);
    },
  );
}
