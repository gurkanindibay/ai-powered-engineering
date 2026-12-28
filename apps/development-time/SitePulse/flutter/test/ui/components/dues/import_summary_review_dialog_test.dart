@Tags(['ui', 'finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

ReconciliationQueueItem _matched(
  String id, {
  required String block,
  required int unitNo,
  required String sender,
  required String amount,
  String? balance,
}) => ReconciliationQueueItem(
  matchId: id,
  transaction: BankStatementParsedItem(
    transactionId: 'TXN-$id',
    date: DateTime(2026, 11, 19),
    amount: Decimal.parse(amount),
    currency: 'TRY',
    description: 'Aidat $id',
    senderName: sender,
  ),
  matchedBlock: block,
  matchedUnitNumber: unitNo,
  matchedUnitId: '$unitNo',
  matchedResidentName: 'Resident $unitNo',
  confidenceScore: 95,
  outstandingBalance: balance == null ? null : Decimal.parse(balance),
  amountMatchesBalance: balance != null && amount == balance,
  status: 'ONAY_BEKLIYOR',
);

void main() {
  test('describeImportAllocation covers exact, overpayment, partial, and advance', () {
    expect(
      describeImportAllocation(
        _matched('1', block: 'A Blok', unitNo: 1, sender: 'Ali', amount: '1500.00', balance: '1500.00'),
      ),
      'Borcun tamamı (${formatTry(Decimal.parse('1500.00'))})',
    );
    expect(
      describeImportAllocation(
        _matched('2', block: 'A Blok', unitNo: 2, sender: 'Veli', amount: '1700.00', balance: '1500.00'),
      ),
      '${formatTry(Decimal.parse('1500.00'))} borç + ${formatTry(Decimal.parse('200.00'))} avans',
    );
    expect(
      describeImportAllocation(
        _matched('3', block: 'A Blok', unitNo: 3, sender: 'Ayşe', amount: '500.00', balance: '1500.00'),
      ),
      'Kısmi ödeme (${formatTry(Decimal.parse('1500.00'))} borçtan)',
    );
    expect(
      describeImportAllocation(
        _matched('4', block: 'A Blok', unitNo: 4, sender: 'Can', amount: '600.00'),
      ),
      'Avans / peşin ödeme',
    );
  });

  // covers: SC-07-02-07
  testWidgets('lists matched transfers with flat, payer, amount, allocation and allows deselecting', (
    tester,
  ) async {
    List<String> confirmedIds = const [];
    final queue = [
      _matched('m1', block: 'A Blok', unitNo: 1, sender: 'Ali Kaya', amount: '1500.00', balance: '1500.00'),
      _matched('m2', block: 'B Blok', unitNo: 2, sender: 'Zeynep Ak', amount: '1700.00', balance: '1500.00'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: queue,
            fileName: 'statement.xlsx',
            onConfirm: (ids, _) async {
              confirmedIds = ids;
              return true;
            },
            onShowUnmatched: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:1 · Ali Kaya'), findsOneWidget);
    expect(find.text('B Blok D:2 · Zeynep Ak'), findsOneWidget);
    expect(find.text('Eşleşen Daireler (2)'), findsOneWidget);
    expect(find.text('Seçili Eşleşenleri Onayla & Kaydet (2)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('import_matched_row_m1')));
    await tester.pumpAndSettle();

    expect(find.text('Eşleşen Daireler (1/2)'), findsOneWidget);
    expect(find.text('Seçili Eşleşenleri Onayla & Kaydet (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('import_matched_row_m2')));
    await tester.pumpAndSettle();

    expect(find.text('Eşleşen Daireler (0/2)'), findsOneWidget);
    final confirmButton = tester.widget<ElevatedButton>(
      find.byKey(const Key('btn_confirm_matched_import')),
    );
    expect(confirmButton.onPressed, isNull);
    expect(confirmedIds, isEmpty);

    await tester.tap(find.byKey(const Key('import_matched_row_m2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirm_matched_import')));
    await tester.pumpAndSettle();
    expect(confirmedIds, ['m2']);
  });

  // covers: SC-07-02-07
  testWidgets('falls back cleanly when sender, resident, or block metadata is missing', (
    tester,
  ) async {
    final queue = [
      ReconciliationQueueItem(
        matchId: 'f1',
        transaction: BankStatementParsedItem(
          transactionId: 'TXN-f1',
          date: DateTime(2026, 11, 19),
          amount: Decimal.parse('500.00'),
          currency: 'TRY',
          description: 'No sender',
          senderName: '',
        ),
        matchedUnitId: '5',
        matchedBlock: '',
        matchedUnitNumber: 5,
        matchedResidentName: 'Fatma Demir',
        confidenceScore: 80,
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
      ),
      ReconciliationQueueItem(
        matchId: 'f2',
        transaction: BankStatementParsedItem(
          transactionId: 'TXN-f2',
          date: DateTime(2026, 11, 19),
          amount: Decimal.parse('400.00'),
          currency: 'TRY',
          description: 'No flat metadata',
        ),
        matchedResidentName: 'Ayşe Kaya',
        confidenceScore: 70,
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: queue,
            fileName: 'fallback.xlsx',
            onConfirm: (_, _) async => true,
            onShowUnmatched: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('D:5 · Fatma Demir'), findsOneWidget);
    expect(find.text('Eşleşen Daireler (1)'), findsOneWidget);
    expect(find.text('Eşleşemeyen (1)'), findsOneWidget);
    expect(find.byKey(const Key('import_matched_row_f2')), findsNothing);
    expect(find.text('Seçili Eşleşenleri Onayla & Kaydet (1)'), findsOneWidget);
  });

  // covers: SC-07-02-90
  testWidgets('long match lists scroll above the fixed actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 500);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ImportSummaryReviewDialog(
          queue: [
            for (var i = 1; i <= 7; i++)
              _matched('m$i', block: 'A Blok', unitNo: i, sender: 'Kişi $i',
                  amount: '1500.00', balance: '1500.00'),
          ],
          fileName: 'statement.xlsx',
          onConfirm: (_, _) async => true,
          onShowUnmatched: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final area = tester.getRect(find.byType(SingleChildScrollView));
    final button = find.byKey(const Key('btn_confirm_matched_import'));
    final before = tester.getRect(button);
    expect(area.bottom, lessThanOrEqualTo(before.top));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.getRect(button), before);
    expect(
      tester.getRect(find.byKey(const Key('import_matched_row_m7'))).bottom,
      lessThanOrEqualTo(area.bottom),
    );
  });

  // covers: SC-07-02-98
  testWidgets('an owner transfer says the tenant debt stays and can move it', (
    tester,
  ) async {
    Map<String, String> sent = const {};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: [
              _matched(
                'm1',
                block: 'A Blok',
                unitNo: 5,
                sender: 'Can Öztürk',
                amount: '1800.00',
                balance: '1520.00',
              ),
            ],
            fileName: 'statement.xlsx',
            onConfirm: (_, debtors) async {
              sent = debtors;
              return true;
            },
            onShowUnmatched: () {},
            loadPayerRoles: (_) async => const {'m1': ReconciliationPayer('OWNER')},
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '5',
                  debtorType: 'TENANT',
                  principal: Decimal.parse('1520.00'),
                  delayFee: Decimal.zero,
                  total: Decimal.parse('1520.00'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('tutar avansa yazılır'), findsOneWidget);
    expect(find.text('Tahmini: Avans / peşin ödeme'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import_apply_other_m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirm_matched_import')));
    await tester.pumpAndSettle();
    expect(sent, {'m1': 'TENANT'});
  });

  testWidgets('displays authoritative successMessage toast when provided', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ImportSummaryReviewDialog(
                      queue: [
                        _matched(
                          'm1',
                          block: 'A Blok',
                          unitNo: 1,
                          sender: 'Ali Kaya',
                          amount: '1250.50',
                          balance: '1269.26',
                        ),
                      ],
                      fileName: 'statement.xlsx',
                      onConfirm: (_, _) async => true,
                      successMessage: () =>
                          '₺1.250,50 tutarındaki banka aidat transferi onaylandı: ₺1.250,50 borca işlendi, ₺18,76 açık borç kaldı.',
                      onShowUnmatched: () {},
                    ),
                  ),
                );
              },
              child: const Text('open_import_dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('open_import_dialog'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_confirm_matched_import')));
    await tester.pumpAndSettle();

    expect(find.textContaining('₺18,76 açık borç kaldı'), findsOneWidget);
  });
}
