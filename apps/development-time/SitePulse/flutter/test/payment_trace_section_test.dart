import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/payment_trace_section.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

class _Payments implements PaymentsRepository {
  @override
  Future<PaymentStreamResponseDto?> paymentStream({
    required Map<String, String> query,
  }) async => PaymentStreamResponseDto(
    entries: [
      PaymentEntryDto(
        id: 1,
        siteId: '1',
        unitId: '2',
        unitLabel: 'A-1',
        payerName: 'Ayşe',
        payerRole: 'OWNER',
        receiptNumber: 'MKB-1',
        settledPeriods: const ['2026-09'],
        amount: Decimal.parse('100'),
        paymentChannel: 'BANK_STATEMENT',
        settlementStatus: 'SETTLED',
        externalReference: 'BNK-9',
        paymentDate: DateTime(2026, 9, 3),
        createdAt: DateTime(2026, 9, 3),
      ),
    ],
    totalVolume: Decimal.parse('100'),
    settledVolume: Decimal.parse('100'),
    unmatchedVolume: Decimal.zero,
    totalCount: 1,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-09-01-13
  testWidgets('lists each payment with channel, reference and receipt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PaymentTraceSection(repository: _Payments())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Banka Ekstresi'), findsOneWidget);
    expect(find.textContaining('Banka referansı: BNK-9'), findsOneWidget);
    expect(find.textContaining('Mahsup: 2026-09'), findsOneWidget);
    expect(find.text('MKB-1'), findsOneWidget);
  });
}
