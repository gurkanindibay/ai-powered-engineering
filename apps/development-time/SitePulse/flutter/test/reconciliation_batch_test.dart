@Tags(['finance', 'ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/components/dues/month_check_labels.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_reconciliation_repository.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

ReconciliationQueueItem _line(String id, String amount) =>
    ReconciliationQueueItem(
      matchId: id,
      transaction: BankStatementParsedItem(
        transactionId: id,
        date: DateTime(2026, 11, 18),
        amount: Decimal.parse(amount),
        currency: 'TRY',
        description: 'Aidat A-1',
      ),
      matchedUnitId: '1',
      matchedBlock: 'A',
      matchedUnitNumber: 1,
      matchedResidentName: 'Ayşe',
      confidenceScore: 90,
      matchedDueId: 'due-1',
      outstandingBalance: Decimal.parse('1520.00'),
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

  // covers: SC-09-10-94
  test(
    'a month/period token next to a real description becomes the reference',
    () {
      final kasimRow = BankFileParser.parseText(
        '18.11.2026;Kasim-25;Ayşe Kaya daire 1;1500,00',
      ).single;
      expect(kasimRow.rawId, 'Kasim-25');
      expect(kasimRow.description, 'Ayşe Kaya daire 1');

      final ekimRow = BankFileParser.parseText(
        '18.11.2026;Ayşe Kaya daire 1;Ekim25;1500,00',
      ).single;
      expect(ekimRow.rawId, 'Ekim25');
      expect(ekimRow.description, 'Ayşe Kaya daire 1');

      final loneTokenRow = BankFileParser.parseText(
        '18.11.2026;Kasim-25;1500,00',
      ).single;
      expect(loneTokenRow.rawId, startsWith('AUTO-'));
      expect(loneTokenRow.description, 'Kasim-25');
    },
  );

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

  testWidgets(
    'cross-date batch preview uses server-simulated remaining debt and refreshes on uncheck',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nov16 = DateTime(2026, 11, 16);
      final nov17 = DateTime(2026, 11, 17);
      final line1 = ReconciliationQueueItem(
        matchId: 'm-16',
        transaction: BankStatementParsedItem(
          transactionId: 'tx-16',
          date: nov16,
          amount: Decimal.parse('1500.00'),
          currency: 'TRY',
          description: 'Aidat A-1',
        ),
        matchedUnitId: '1',
        matchedBlock: 'A',
        matchedUnitNumber: 1,
        matchedResidentName: 'Ayşe',
        confidenceScore: 95,
        matchedDueId: 'due-1',
        outstandingBalance: Decimal.parse('1522.50'),
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
        notes: null,
      );
      final line2 = ReconciliationQueueItem(
        matchId: 'm-17',
        transaction: BankStatementParsedItem(
          transactionId: 'tx-17',
          date: nov17,
          amount: Decimal.parse('500.00'),
          currency: 'TRY',
          description: 'Aidat A-1',
        ),
        matchedUnitId: '1',
        matchedBlock: 'A',
        matchedUnitNumber: 1,
        matchedResidentName: 'Ayşe',
        confidenceScore: 95,
        matchedDueId: 'due-1',
        outstandingBalance: Decimal.parse('1522.50'),
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
        notes: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportSummaryReviewDialog(
              queue: [line1, line2],
              fileName: 'ekstre.csv',
              onConfirm: (_, _) async => true,
              onShowUnmatched: () {},
              loadDebtQuote: (date) async => ReconciliationDebtQuote(
                items: [
                  UnitDebtQuote(
                    unitId: '1',
                    debtorType: 'OWNER',
                    principal: Decimal.parse('1500.00'),
                    delayFee: date == nov16
                        ? Decimal.parse('15.00')
                        : Decimal.parse('17.50'),
                    total: date == nov16
                        ? Decimal.parse('1515.00')
                        : Decimal.parse('1517.50'),
                  ),
                ],
              ),
              loadBatchPayerRoles: (
                items, {
                selectedMatchIds,
                debtorAssignments = const {},
              }) async {
                final firstChecked = selectedMatchIds?.contains('m-16') ?? true;
                return {
                  'm-16': ReconciliationPayer(
                    'OWNER',
                    payableDebt: Decimal.parse('1515.00'),
                    debtors: [
                      UnitDebtQuote(
                        unitId: '1',
                        debtorType: 'OWNER',
                        principal: Decimal.parse('1500.00'),
                        delayFee: Decimal.parse('15.00'),
                        total: Decimal.parse('1515.00'),
                      ),
                    ],
                  ),
                  'm-17': ReconciliationPayer(
                    'OWNER',
                    payableDebt: firstChecked
                        ? Decimal.parse('15.02')
                        : Decimal.parse('1517.50'),
                    debtors: [
                      UnitDebtQuote(
                        unitId: '1',
                        debtorType: 'OWNER',
                        principal: Decimal.parse(firstChecked ? '15.00' : '1500.00'),
                        delayFee: Decimal.parse(firstChecked ? '0.02' : '17.50'),
                        total: Decimal.parse(firstChecked ? '15.02' : '1517.50'),
                      ),
                    ],
                  ),
                };
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mevcut Borç: ₺15,02'), findsOneWidget);
      expect(find.text('Tahmini: ₺15,02 borç + ₺484,98 avans'), findsOneWidget);
      expect(find.textContaining('₺17,50'), findsNothing);

      // Unchecking the first line updates the second line to the full 17.11 debt.
      await tester.tap(find.byKey(const Key('import_matched_row_m-16')));
      await tester.pumpAndSettle();

      expect(find.text('Mevcut Borç: ₺1.517,50'), findsOneWidget);
      expect(
        find.text('Tahmini: Kısmi ödeme (₺1.517,50 borçtan)'),
        findsOneWidget,
      );
    },
  );

  test(
    'payerRoles sends batch simulation fields and parses per-line simulated debtors',
    () async {
      late Map<String, dynamic> sentBody;
      final repository = ApiReconciliationRepository(
        client: SitePulseApiClient(
          transport: MockClient((request) async {
            sentBody = json.decode(request.body) as Map<String, dynamic>;
            return http.Response.bytes(
              utf8.encode(
                json.encode({
                  'items': [
                    {
                      'match_id': 'm-17',
                      'payer_role': 'OWNER',
                      'has_payable_debt': true,
                      'payable_debt': '15.02',
                      'assignment_debts': {'OWNER': '15.02'},
                      'debtors': [
                        {
                          'unit_id': '1',
                          'debtor_type': 'OWNER',
                          'principal': '15.00',
                          'delay_fee': '0.02',
                          'total': '15.02',
                        },
                      ],
                    },
                  ],
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        ),
      );

      final result = await repository.payerRoles(
        siteId: 'site-1',
        items: [_line('m-17', '500.00')],
        selectedMatchIds: const {'m-17'},
        debtorAssignments: const {'m-17': 'OWNER'},
        settlesOwnerCapitalDues: true,
      );

      final sentLines = sentBody['lines'] as List<dynamic>;
      expect(sentLines, hasLength(1));
      final sentLine = sentLines.single as Map<String, dynamic>;
      expect(sentLine['amount'], '500');
      expect(sentLine['description'], 'Aidat A-1');
      expect(sentLine['included_in_batch'], isTrue);
      expect(sentLine['assigned_debtor_role'], 'OWNER');
      expect(sentLine['settles_owner_capital_dues'], isTrue);

      final payer = result['m-17']!;
      expect(payer.payableDebt, Decimal.parse('15.02'));
      expect(payer.debtors, hasLength(1));
      expect(payer.debtors!.single.principal, Decimal.parse('15.00'));
      expect(payer.debtors!.single.delayFee, Decimal.parse('0.02'));
      expect(payer.debtors!.single.total, Decimal.parse('15.02'));
    },
  );
}
