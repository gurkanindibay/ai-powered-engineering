import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/accountant_queues_section.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

class _Payments implements PaymentsRepository {
  @override
  Future<List<ReconciliationQueueItem>> openBankLines() async => const [];

  @override
  Future<PaymentStreamResponseDto?> paymentStream({
    required Map<String, String> query,
  }) async => PaymentStreamResponseDto.fromJson({
    'entries': [
      {
        'id': 1,
        'unit_label': 'A-1',
        'payer_name': 'Ali',
        'amount': '750.00',
        'receipt_number': 'MKZ-1',
        'payment_date': '2026-11-18T09:00:00Z',
      },
    ],
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoSender extends _Payments {
  @override
  Future<List<ReconciliationQueueItem>> openBankLines() async => [
    ReconciliationQueueItem(
      matchId: 'm-1',
      transaction: BankStatementParsedItem(
        transactionId: 'TX-1',
        date: DateTime(2026, 11, 18),
        amount: Decimal.parse('777.77'),
        currency: 'TRY',
        description: 'EFT',
      ),
      matchedUnitId: null,
      matchedBlock: null,
      matchedUnitNumber: null,
      matchedResidentName: null,
      confidenceScore: 0,
      matchedDueId: null,
      outstandingBalance: null,
      amountMatchesBalance: false,
      status: 'ESLESTIRILEMEDI',
      notes: null,
    ),
  ];
}

class _Collections implements PaymentsPhase3Repository {
  @override
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) async => CollectionsWorkspaceData.fromJson({
    'as_of_date': '2026-11-19',
    'total_outstanding': '500.00',
    'rows': [
      {
        'unit_id': '2',
        'unit_label': 'A-2',
        'resident_name': 'Ayşe',
        'overdue_outstanding': '500.00',
        'total_outstanding': '500.00',
        'oldest_days_overdue': 9,
      },
    ],
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TwoRows extends _Collections {
  @override
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) async => CollectionsWorkspaceData.fromJson({
    'as_of_date': '2026-11-19',
    'total_outstanding': '1200.00',
    'rows': [
      {
        'unit_id': '1',
        'unit_label': 'A-smaller',
        'overdue_outstanding': '100.00',
        'total_outstanding': '900.00',
      },
      {
        'unit_id': '2',
        'unit_label': 'B-larger',
        'overdue_outstanding': '300.00',
        'total_outstanding': '300.00',
      },
    ],
  });
}

class _Reminded extends _Collections {
  @override
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) async => CollectionsWorkspaceData.fromJson({
    'as_of_date': '2026-12-29',
    'total_outstanding': '500.00',
    'rows': [
      {
        'unit_id': '2',
        'unit_label': 'A-2',
        'overdue_outstanding': '500.00',
        'total_outstanding': '500.00',
        'oldest_days_overdue': 9,
        'last_reminder_on': '2026-12-29',
      },
    ],
  });
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    PaymentsPhase3Repository? collections,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantQueuesSection(
              payments: _Payments(),
              collections: collections ?? _Collections(),
              today: DateTime(2026, 11, 18, 15),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // covers: SC-09-10-96
  testWidgets('a bank exception with no sender does not print null', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantQueuesSection(
              payments: _NoSender(),
              collections: _Collections(),
              today: DateTime(2026, 11, 18, 15),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Bilinmiyor · ₺777,77'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  // covers: SC-11-07-07
  testWidgets('shows bank exceptions and overdue flats', (tester) async {
    await pump(tester);
    expect(find.text('Bekleyen banka satırı yok.'), findsOneWidget);
    expect(find.text('Geciken daireler (1)'), findsOneWidget);
    expect(
      find.textContaining('9 gün gecikme · hatırlatma yok'),
      findsOneWidget,
    );
  });

  // covers: SC-11-07-13
  testWidgets('shows the last reminder day as dd.MM.yyyy', (tester) async {
    await pump(tester, collections: _Reminded());
    expect(
      find.textContaining('son hatırlatma 29.12.2026'),
      findsOneWidget,
    );
  });

  testWidgets('orders overdue flats by the overdue amount shown', (
    tester,
  ) async {
    await pump(tester, collections: _TwoRows());
    expect(
      tester.getTopLeft(find.textContaining('B-larger')).dy,
      lessThan(tester.getTopLeft(find.textContaining('A-smaller')).dy),
    );
  });

  // covers: SC-11-07-96
  testWidgets('summarises the queues and lists each payment once', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('0 · ₺0,00'), findsOneWidget);
    expect(find.text('1 · ₺500,00'), findsOneWidget);
    expect(find.text('1 · ₺750,00'), findsOneWidget);
    expect(find.text('Bugün (1)'), findsOneWidget);
    expect(find.text('MKZ-1'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('Geciken daireler (1)')).dy,
      lessThan(tester.getTopLeft(find.text('Ödemeler / Makbuzlar')).dy),
    );
  });

  // covers: SC-11-07-97
  testWidgets('opens an overdue flat with its debt', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('overdue_unit_2')));
    await tester.pumpAndSettle();

    expect(find.text('Borçlu aylar'), findsOneWidget);
    expect(find.text('İletişim'), findsOneWidget);
  });

  // covers: SC-11-07-91
  test('a cancelled payment and its reversal are told apart', () {
    final entries = PaymentStreamResponseDto.fromJson({
      'entries': [
        {'id': 1, 'amount': '1522.50'},
        {
          'id': 2,
          'amount': '1522.50',
          'entry_type': 'REVERSAL',
          'reverses_entry_id': 1,
        },
        {'id': 3, 'amount': '100.00'},
      ],
    }).entries;
    expect(
      [for (final e in entries) paymentCancellationLabel(e, entries)],
      ['İptal edildi', 'İptal (iade) kaydı', null],
    );
  });
}
