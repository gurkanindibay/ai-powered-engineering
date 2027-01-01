@Tags(['ui', 'finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';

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

class _StatementsWithYears extends _Statements
    implements ResidentYearStatementRepository {
  @override
  Future<List<ResidentYearStatement>> yearStatements(String unitId) async => [
    ResidentYearStatement.fromJson(const {
      'fiscal_year': 2027,
      'is_final': true,
      'debtor_type': 'OWNER',
      'opening_balance': '0.00',
      'charges': '100.00',
      'late_fees': '0.00',
      'paid': '100.00',
      'closing_balance': '0.00',
    }),
  ];

  @override
  Future<List<int>> yearStatementPdf(String unitId, int fiscalYear) async =>
      const [];
}

void main() {
  setUpAll(registerDataRepositories);

  // covers: SC-07-20-17
  testWidgets('the yearly statement is offered above the statement details', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient((_) async => http.Response('[]', 200));
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '5',
          subtitle: 'A Blok D:5',
          repository: _StatementsWithYears(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Yıllık ekstre')).dy,
      lessThan(tester.getTopLeft(find.textContaining('R-1')).dy),
    );
  });

  // covers: SC-11-02-07
  testWidgets('resident privacy settings appear before statement details', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '5',
          subtitle: 'A Blok D:5',
          repository: _Statements(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final privacy = find.byKey(const Key('open_privacy'));
    expect(privacy, findsOneWidget);
    expect(
      tester.getTopLeft(privacy).dy,
      lessThan(tester.getTopLeft(find.text('Ekstreyi indir (PDF)')).dy),
    );
  });

  // covers: SC-07-20-17
  testWidgets('the pay bar and statement jumps sit above the receipts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '5',
          subtitle: 'A Blok D:5',
          repository: _Statements(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('statement_jump_pay')), findsOneWidget);
    expect(find.byKey(const Key('statement_jump_receipts')), findsOneWidget);
    expect(find.text('Ödeme ve talepler'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Ödeme ve talepler')).dy,
      lessThan(tester.getTopLeft(find.textContaining('R-1')).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('statement_jump_receipts'))).dy,
      lessThan(tester.getTopLeft(find.textContaining('R-1')).dy),
    );
  });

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

    expect(find.byKey(const Key('open_privacy')), findsNothing);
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
