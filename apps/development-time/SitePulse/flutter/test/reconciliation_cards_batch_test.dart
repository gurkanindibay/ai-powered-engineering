@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_queue_item_card.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

ReconciliationQueueItem _line(
  String id,
  String amount, {
  String unitId = '1',
  String block = 'A',
  int unitNumber = 1,
  String outstanding = '1520.00',
}) => ReconciliationQueueItem(
  matchId: id,
  transaction: BankStatementParsedItem(
    transactionId: id,
    date: DateTime(2026, 11, 18),
    amount: Decimal.parse(amount),
    currency: 'TRY',
    description: 'Aidat $block-$unitNumber',
  ),
  matchedUnitId: unitId,
  matchedBlock: block,
  matchedUnitNumber: unitNumber,
  matchedResidentName: 'Ayşe',
  confidenceScore: 90,
  matchedDueId: 'due-$unitId',
  outstandingBalance: Decimal.parse(outstanding),
  amountMatchesBalance: false,
  status: 'ONAY_BEKLIYOR',
  notes: null,
);

void main() {
  // covers: SC-07-02-20
  testWidgets('a pending row checkbox names the flat and amount', (tester) async {
    final semantics = tester.ensureSemantics();
    final controller = DashboardController(startAuthenticated: true, isTestMode: true)..loadTestFixtures();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: ReconciliationQueueItemCard(
        controller: controller,
        item: _line('a-1', '1500.00', unitNumber: 2),
        selectedMatchIds: <String>{},
        update: (_) {},
      )),
    )));
    final label = tester.getSemantics(find.byType(Checkbox)).label;
    expect(label, contains('A'));
    expect(label, contains('2'));
    expect(label, contains('1.500,00'));
    semantics.dispose();
  });

  // covers: SC-09-10-93
  testWidgets('review cards account for earlier lines of the same batch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..setReconciliationQueueForTesting([
        _line('a-1', '1500.00', outstanding: '1522.50'),
        _line('a-2', '500.00', outstanding: '1522.50'),
      ]);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BankStatementReconciliationPage(
            controller: controller,
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '1',
                  debtorType: 'OWNER',
                  principal: Decimal.parse('1500.00'),
                  delayFee: Decimal.parse('22.50'),
                  total: Decimal.parse('1522.50'),
                ),
              ],
            ),
            loadPayerRoles: (_) async => {
              'a-1': ReconciliationPayer(
                'OWNER',
                payableDebt: Decimal.parse('1522.50'),
              ),
              'a-2': ReconciliationPayer(
                'OWNER',
                payableDebt: Decimal.parse('1522.50'),
              ),
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cards = find.byType(ReconciliationQueueItemCard);
    expect(cards, findsNWidgets(2));

    expect(
      find.descendant(
        of: cards.at(0),
        matching: find.text('Mevcut Borç: ₺1.522,50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(0),
        matching: find.text('Tahmini: Kısmi ödeme (₺1.522,50 borçtan)'),
      ),
      findsOneWidget,
    );

    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Mevcut Borç: ₺22,50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Tahmini: ₺22,50 borç + ₺477,50 avans'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Mevcut Borç: ₺1.522,50'),
      ),
      findsNothing,
    );

    // Unchecking the first line removes it from the second line's offset,
    // and the first line never offsets against the still-checked second line.
    await tester.tap(
      find.descendant(of: cards.at(0), matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: cards.at(0),
        matching: find.text('Mevcut Borç: ₺1.522,50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Mevcut Borç: ₺1.522,50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Tahmini: Kısmi ödeme (₺1.522,50 borçtan)'),
      ),
      findsOneWidget,
    );
  });

  // covers: SC-09-10-93
  testWidgets('review cards show debt and advance when two lines exceed debt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..setReconciliationQueueForTesting([
        _line(
          'd-1',
          '1000.00',
          unitId: '3',
          block: 'D',
          unitNumber: 3,
          outstanding: '1250.50',
        ),
        _line(
          'd-2',
          '500.00',
          unitId: '3',
          block: 'D',
          unitNumber: 3,
          outstanding: '1250.50',
        ),
      ]);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BankStatementReconciliationPage(
            controller: controller,
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '3',
                  debtorType: 'OWNER',
                  principal: Decimal.parse('1200.00'),
                  delayFee: Decimal.parse('50.50'),
                  total: Decimal.parse('1250.50'),
                ),
              ],
            ),
            loadPayerRoles: (_) async => {
              'd-1': ReconciliationPayer(
                'OWNER',
                payableDebt: Decimal.parse('1250.50'),
              ),
              'd-2': ReconciliationPayer(
                'OWNER',
                payableDebt: Decimal.parse('1250.50'),
              ),
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cards = find.byType(ReconciliationQueueItemCard);
    expect(cards, findsNWidgets(2));

    expect(
      find.descendant(
        of: cards.at(0),
        matching: find.text('Tahmini: Kısmi ödeme (₺1.250,50 borçtan)'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Mevcut Borç: ₺250,50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cards.at(1),
        matching: find.text('Tahmini: ₺250,50 borç + ₺249,50 avans'),
      ),
      findsOneWidget,
    );
  });
}
