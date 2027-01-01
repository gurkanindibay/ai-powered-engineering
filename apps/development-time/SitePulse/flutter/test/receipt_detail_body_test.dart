import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/receipt_detail_body.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-11-07-95
  // covers: SC-09-04-24
  testWidgets('shows date, flat, channel, statement line and PDF', (
    tester,
  ) async {
    final receipt = PaymentReceiptDto.fromJson({
      'receipt_number': 'TAH-2026-000001',
      'unit_label': 'A-1',
      'payer_name': 'Ayşe Kaya',
      'total_amount': '1500.00',
      'payment_channel': 'BANK_STATEMENT',
      'channel_reference': 'REF-1',
      'issued_at': '2026-11-05T09:00:00Z',
      'bank_line': {
        'date': '2026-11-04',
        'amount': '1500.00',
        'description': 'HAVALE AYSE KAYA A-1',
        'sender_name': 'AYSE KAYA',
        'sender_iban': 'TR330006100519786457841326',
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReceiptDetailBody(
              receipt: receipt,
              settledPeriods: const ['2026-11'],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Makbuz bilgileri'), findsOneWidget);
    expect(find.text('Dağıtım'), findsOneWidget);
    expect(find.text('Banka ekstre satırı'), findsOneWidget);
    expect(find.text('Tarih: 05.11.2026'), findsOneWidget);
    expect(find.text('Daire: A-1'), findsOneWidget);
    expect(find.text('Kanal: Banka Ekstresi'), findsOneWidget);
    expect(find.text('Mahsup edilen aylar: 2026-11'), findsOneWidget);
    expect(find.text('HAVALE AYSE KAYA A-1'), findsOneWidget);
    expect(find.textContaining('Gönderen IBAN: TR33'), findsOneWidget);
    expect(find.byKey(const Key('receipt_detail_pdf')), findsOneWidget);
  });
}
