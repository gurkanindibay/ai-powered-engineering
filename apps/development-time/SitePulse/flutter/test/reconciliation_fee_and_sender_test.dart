import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/components/manual_unit_assignment_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_debt_view.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_queue_item_card.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';

FlatPaymentStatus _flat() => FlatPaymentStatus(
  id: '3',
  block: 'A',
  unitNo: 3,
  residentName: 'Oya Çelik',
  isPaid: false,
  amountDue: Decimal.parse('1500.00'),
  daysOverdue: 10,
);

ReconciliationQueueItem _row() => ReconciliationController.buildQueueFromRows(
  [
    (
      rawId: 'TX-1520',
      date: DateTime(2026, 11, 18),
      amount: Decimal.parse('1500.00'),
      description: 'HAVALE - Gönderen: SEVGİ ŞAHİN, daire 3',
      senderName: 'SEVGİ ŞAHİN',
      isIncoming: true,
    ),
  ],
  fallbackPrefix: 'TXN-ROW',
  existingQueue: const [],
  flatsList: [_flat()],
  processedTransactionIds: {},
  processedUnitKeys: {},
).single;

void main() {
  // covers: SC-09-04-15
  test('the statement sender travels with the row to the server', () {
    final row = _row();

    expect(row.transaction.senderName, 'SEVGİ ŞAHİN');
    expect(row.toJson('1')['transaction']['sender_name'], 'SEVGİ ŞAHİN');
  });

  // covers: SC-09-04-15
  test('a receipt naming a debtor without a role gives the payer no role', () {
    final receipt = PaymentReceiptDto.fromJson({
      'payer_name': 'SEVGİ ŞAHİN',
      'payer_role': 'TENANT',
      'on_behalf_of_name': 'Oya Çelik',
    });

    expect(receipt.payerRelation, isNull);
    expect(receipt.onBehalfOfType, DebtorType.tenant);
  });

  // covers: SC-09-10-05
  testWidgets('the flat picker shows the late fee split, not a 100% match', (
    tester,
  ) async {
    DateTime? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          item: _row(),
          flats: [_flat()],
          loadDebtQuote: (valueDate) async {
            asked = valueDate;
            return ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '3',
                  debtorType: 'TENANT',
                  principal: Decimal.parse('1500.00'),
                  delayFee: Decimal.parse('20.00'),
                  total: Decimal.parse('1520.00'),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(asked, DateTime(2026, 11, 18));
    expect(find.textContaining('1.520,00'), findsOneWidget);
    expect(find.textContaining('gecikme tazminatı ₺20,00'), findsOneWidget);
    expect(find.text('%100 Tutar Eşleşmesi'), findsNothing);

    await tester.tap(find.textContaining('A Blok').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  testWidgets('a failed quote is reported, never shown as a match', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          item: _row(),
          flats: [_flat()],
          loadDebtQuote: (_) => Future.error(StateError('offline')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Gecikme tazminatı dahil borç hesaplanamadı.'),
      findsOneWidget,
    );
    expect(find.text('%100 Tutar Eşleşmesi'), findsNothing);
  });

  // covers: SC-09-10-05
  testWidgets('the bulk approval list estimates against the fee-inclusive debt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: [_row()],
            fileName: 'ekstre.csv',
            onConfirm: (_, _) async => true,
            onShowUnmatched: () {},
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '3',
                  debtorType: 'TENANT',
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

    expect(find.textContaining('Borcun tamamı'), findsNothing);
    expect(find.textContaining('Kısmi ödeme'), findsOneWidget);
    expect(find.textContaining('gecikme tazminatı ₺20,00'), findsOneWidget);
    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  // covers: SC-09-10-05
  testWidgets('each debtor of a unit is labelled with its role', (tester) async {
    UnitDebtQuote debt(String type) => UnitDebtQuote(
      unitId: '3',
      debtorType: type,
      principal: Decimal.parse('100.00'),
      delayFee: Decimal.zero,
      total: Decimal.parse('100.00'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchedDebtPanel(
            quote: Future.value(
              ReconciliationDebtQuote(items: [debt('TENANT'), debt('OWNER')]),
            ),
            unitId: '3',
            paying: Decimal.parse('100.00'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Kiracı · Mevcut Borç'), findsOneWidget);
    expect(find.textContaining('Kat Maliki · Mevcut Borç'), findsOneWidget);
  });

  // covers: SC-09-10-09
  testWidgets('the full-screen row warns about an unpaid late fee', (
    tester,
  ) async {
    final row = _row().copyWith(notes: exactAmountMatchNote);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReconciliationQueueItemCard(
              controller: DashboardController(),
              item: row,
              selectedMatchIds: {},
              update: (fn) => fn(),
              quote: Future.value(
                ReconciliationDebtQuote(
                  items: [
                    UnitDebtQuote(
                      unitId: '3',
                      debtorType: 'TENANT',
                      principal: Decimal.parse('1500.00'),
                      delayFee: Decimal.parse('20.00'),
                      total: Decimal.parse('1520.00'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(exactAmountMatchNote), findsNothing);
    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  // covers: SC-11-09-07
  testWidgets('a pending line assigned by hand is not labelled unmatched', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReconciliationQueueItemCard(
              controller: DashboardController(),
              item: _row().copyWith(
                status: 'ESLESTIRILEMEDI',
                assignedUnitId: '3',
              ),
              selectedMatchIds: {},
              update: (fn) => fn(),
              quote: Future.value(ReconciliationDebtQuote(items: [])),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Elle eşleştirildi'), findsOneWidget);
    expect(find.text('Daire Bulunamadı'), findsNothing);
  });
}
