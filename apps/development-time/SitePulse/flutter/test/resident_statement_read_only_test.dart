@Tags(['ui', 'finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

class _Statements implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async => ResidentStatement(
    unitId: unitId,
    unitLabel: 'A Blok D:5',
    asOf: DateTime(2026, 12, 20),
    debtors: const [],
    receipts: [
      StatementReceipt(
        receiptNumber: 'R-1',
        receiptType: 'COLLECTION',
        issuedAt: null,
        payerRole: 'OWNER',
        paymentChannel: 'CASH',
        totalAmount: Decimal.parse('100.00'),
        reversed: false,
      ),
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-07-16-07
  testWidgets('the read-only statement offers receipt PDFs but no statement export', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '5',
          subtitle: 'A Blok D:5',
          repository: _Statements(),
          staffView: true,
          readOnlyRole: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Salt okunur görünüm'), findsOneWidget);
    expect(find.textContaining('R-1'), findsOneWidget);
    // #2003: the receipt route allows FinanceRead; the statement export is
    // the resident's own.
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    expect(find.byKey(const Key('statement_export_button')), findsNothing);
    expect(find.text('Ekstreyi indir (PDF)'), findsNothing);

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Makbuz PDF indir'), findsOneWidget);
  });
}
