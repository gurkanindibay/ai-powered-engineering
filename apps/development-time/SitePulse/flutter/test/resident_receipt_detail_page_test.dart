import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/dashboard/dialogs/resident_receipt_detail_page.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

PaymentReceiptDto _receipt({
  String? taxId,
  List<AllocationBreakdownItemDto> breakdown = const [],
}) => PaymentReceiptDto(
  id: 1,
  siteId: '1',
  unitId: '1',
  receiptNumber: 'RCP-2026-0001',
  sequenceNumber: 1,
  payerName: 'Ahmet Yılmaz',
  payerRole: 'OWNER',
  totalAmount: Decimal.parse('2000.00'),
  paymentChannel: 'MANUAL',
  allocatedPrincipal: Decimal.parse('1800.00'),
  allocatedPenalty: Decimal.parse('200.00'),
  allocatedAdvance: Decimal.zero,
  allocationBreakdown: breakdown,
  verificationHash: 'hash',
  issuedAt: DateTime(2026, 1, 5),
  issuerTaxId: taxId,
);

Widget _page(Future<PaymentReceiptDto?> Function() load) => MaterialApp(
  home: ResidentReceiptDetailPage(
    key: UniqueKey(),
    loadReceipt: load,
    transactionTitle: 'Aidat Ödemesi',
    transactionAmount: Decimal.parse('2000.00'),
    transactionDate: '05.01.2026',
    transactionSubtitle: 'Ocak aidatı',
    siteAndUnitLabel: 'Site A • A-14',
  ),
);

void main() {
  testWidgets('shows a spinner while the receipt loads', (tester) async {
    await tester.pumpWidget(
      _page(() => Future.any(<Future<PaymentReceiptDto?>>[])),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('null receipt keeps the summary and retries on demand', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _page(() async {
        calls++;
        return calls == 1 ? null : _receipt();
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.receiptUnavailable), findsOneWidget);
    expect(find.text('Aidat Ödemesi'), findsOneWidget);
    expect(find.text('Ocak aidatı'), findsOneWidget);
    expect(find.text(formatTry(Decimal.parse('2000.00'))), findsOneWidget);

    await tester.tap(find.text(AppStrings.retry));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text(AppStrings.receiptUnavailable), findsNothing);
    expect(find.text('RCP-2026-0001'), findsWidgets);
  });

  testWidgets('shows the site tax id only when present', (tester) async {
    await tester.pumpWidget(_page(() async => _receipt(taxId: '1234567890')));
    await tester.pumpAndSettle();
    expect(find.text('1234567890'), findsOneWidget);
    expect(find.text(AppStrings.receiptRowTaxId), findsOneWidget);

    await tester.pumpWidget(_page(() async => _receipt()));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.receiptRowTaxId), findsNothing);
  });

  testWidgets('falls back to a lump allocation without a breakdown', (
    tester,
  ) async {
    await tester.pumpWidget(_page(() async => _receipt()));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.receiptAllocatedToDebts), findsOneWidget);
    for (final label in [
      AppStrings.receiptRowDate,
      AppStrings.receiptRowSiteUnit,
      AppStrings.receiptRowDescription,
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.pumpWidget(
      _page(
        () async => _receipt(
          breakdown: [
            AllocationBreakdownItemDto(
              period: '2026-01',
              expenseType: 'CAPITAL_DUES',
              principalPaid: Decimal.parse('1800.00'),
              penaltyPaid: Decimal.parse('200.00'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.receiptAllocatedToDebts), findsNothing);
    expect(
      find.text('2026-01 • ${AppStrings.receiptExpenseCapital}'),
      findsOneWidget,
    );
  });
}
