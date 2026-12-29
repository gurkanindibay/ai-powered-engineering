@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/components/dues/month_check_labels.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_queue_item_card.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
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
}) =>
    ReconciliationQueueItem(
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
  // covers: SC-09-10-93
  testWidgets('a later line of the batch sees what an earlier one paid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: [_line('m-1', '1500.00'), _line('m-2', '500.00')],
            fileName: 'ekstre.csv',
            onConfirm: (_, _) async => true,
            onShowUnmatched: () {},
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '1',
                  debtorType: 'OWNER',
                  principal: Decimal.parse('1500.00'),
                  delayFee: Decimal.parse('20.00'),
                  total: Decimal.parse('1520.00'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
    expect(find.textContaining('₺1.020,00 eksik kalır'), findsNothing);
    expect(find.textContaining('₺20,00 borç + ₺480,00 avans'), findsOneWidget);
  });

  // covers: SC-09-10-93
  testWidgets(
    'review cards on reconciliation page account for earlier lines of the same batch',
    (tester) async {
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
    },
  );

  // covers: SC-09-10-93
  testWidgets(
    'review cards show remaining debt and advance when two payments exceed total debt',
    (tester) async {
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
    },
  );

  // covers: SC-09-10-94
  test('a pasted headerless line keeps its bank reference', () {
    final row = BankFileParser.parseText(
      '18.11.2026;Ayşe Kaya daire 1;1500,00;REF-AUD5-001',
    ).single;

    expect(row.rawId, 'REF-AUD5-001');
    expect(row.description, 'Ayşe Kaya daire 1');

    final shortRef = BankFileParser.parseText(
      '18.11.2026;Ayşe Kaya daire 1;1500,00;REF-XYZ-9',
    ).single;
    expect(shortRef.rawId, 'REF-XYZ-9');
    expect(shortRef.description, 'Ayşe Kaya daire 1');

    final refBeforeDesc = BankFileParser.parseText(
      '18.11.2026;REF-XYZ-9;D:3;500,00',
    ).single;
    expect(refBeforeDesc.rawId, 'REF-XYZ-9');
    expect(refBeforeDesc.description, 'D:3');

    final fiveCharRef = BankFileParser.parseText(
      '18.11.2026\tAyşe Kaya daire 1\t1500,00\tREF-9',
    ).single;
    expect(fiveCharRef.rawId, 'REF-9');

    final flatCodeRow = BankFileParser.parseText(
      '18.11.2026;B-102;Ayşe Kaya;1500,00',
    ).single;
    expect(flatCodeRow.rawId, startsWith('AUTO-'));

    final unitWordRow = BankFileParser.parseText(
      '18.11.2026;Daire-1;Ayşe Kaya;1500,00',
    ).single;
    expect(unitWordRow.rawId, startsWith('AUTO-'));
  });

  // covers: SC-09-10-95
  testWidgets('the debt is quoted again after the queue changes', (
    tester,
  ) async {
    var quotes = 0;
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..parseBankStatement('18.11.2026 HAVALE daire 3 ₺250,00');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          home: Scaffold(
            body: BankStatementReconciliationPage(
              controller: controller,
              loadDebtQuote: (_) async {
                quotes++;
                return null;
              },
              loadPayerRoles: (_) async => const {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(quotes, 1);

    controller.parseBankStatement('18.11.2026 HAVALE daire 2 ₺300,00');
    await tester.pumpAndSettle();

    expect(quotes, 2);
  });

  // covers: SC-09-10-97
  test('the month close blocker offers only actions a bank line has', () {
    final (passed, failed) = monthCheckWording('C5');

    expect(passed, 'Banka hareketleri eşleştirildi veya reddedildi.');
    expect(failed, 'Banka hareketleri eşleştirilmeli veya reddedilmeli.');
  });
}
