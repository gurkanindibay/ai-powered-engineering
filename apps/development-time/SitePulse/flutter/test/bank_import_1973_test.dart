@Tags(['finance', 'core'])
library;

import 'dart:ui' show SemanticsAction;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/components/manual_unit_assignment_page.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

FlatPaymentStatus _flat(int number, String iban) => FlatPaymentStatus(
  id: 'unit-$number',
  block: 'A Blok',
  unitNo: number,
  residentName: 'Oya Çelik',
  ownerName: 'Elif Aydın',
  virtualIban: iban,
  amountDue: Decimal.parse('2586.45'),
  daysOverdue: 0,
  isPaid: false,
);

ReconciliationQueueItem _item({
  String description = 'FAST Elif Aydin',
  String? senderName = 'Elif Aydin',
}) => ReconciliationQueueItem(
  matchId: 'match-5',
  transaction: BankStatementParsedItem(
    transactionId: 'tx-5',
    date: DateTime(2026, 12, 5),
    amount: Decimal.parse('2586.45'),
    currency: 'TRY',
    description: description,
    senderName: senderName,
  ),
  matchedUnitId: 'unit-5',
  matchedBlock: 'A Blok',
  matchedUnitNumber: 5,
  matchedResidentName: 'Oya Çelik',
  confidenceScore: 100,
  amountMatchesBalance: true,
  status: 'ONAY_BEKLIYOR',
);

void main() {
  // covers: SC-07-02-13
  test('IBAN enrichment preserves fallback IDs and original sender names', () {
    const iban = 'TR110020500305777635000005';
    const description = 'Gönderen: Elif Aydin';
    final labelled = BankFileParser.parseText(
      'Date;IBAN;Description;Amount\n2026-12-05;$iban;$description;2586.45',
    ).single;
    final original = BankFileParser.parseText(
      'Date;Description;Amount\n2026-12-05;$description;2586.45',
    ).single;
    final unlabelled = BankFileParser.parseText(
      '2026-12-05;$iban;$description;2586.45',
    ).single;
    final unlabelledOriginal = BankFileParser.parseText(
      '2026-12-05;$description;2586.45',
    ).single;
    expect(labelled.rawId, original.rawId);
    expect(unlabelled.rawId, unlabelledOriginal.rawId);
    expect(labelled.senderName, 'Elif Aydin');
    expect(unlabelled.senderName, 'Elif Aydin');
    expect(labelled.description, contains(iban));
    expect(unlabelled.description, contains(iban));
  });

  // covers: SC-07-02-13
  test('pasted IBAN columns survive parsing and identify the right flat', () {
    const iban = 'TR110020500305777635000005';
    final flats = [_flat(4, 'TR110020500305777635000004'), _flat(5, iban)];
    for (final text in [
      '2026-12-05;$iban;FAST Elif Aydin;2586.45',
      'Date;IBAN;Description;Amount\n2026-12-05;$iban;FAST Elif Aydin;2586.45',
    ]) {
      final row = BankFileParser.parseText(text).single;
      final match = ReconciliationController.matchTransactionToRoster(
        description: row.description,
        explicitSender: row.senderName,
        amount: row.amount,
        date: row.date,
        rawId: row.rawId,
        flatsList: flats,
        processedTransactionIds: {},
      );
      expect(match.matchedUnitId, 'unit-5');
      expect(match.status, 'ONAY_BEKLIYOR');
    }
  });

  // covers: SC-07-02-13
  test('name-only transfers require a unique whole-name match', () {
    final flats = [
      _flat(4, 'TR110020500305777635000004'),
      _flat(5, 'TR110020500305777635000005'),
    ];
    ReconciliationQueueItem match(
      String description,
      List<FlatPaymentStatus> roster,
    ) => ReconciliationController.matchTransactionToRoster(
      description: description,
      amount: Decimal.parse('2586.45'),
      date: DateTime(2026, 12, 5),
      rawId: 'tx-name',
      flatsList: roster,
      processedTransactionIds: {},
    );

    final ambiguous = match('FAST Elif Aydin', flats);
    expect(ambiguous.status, 'ESLESTIRILEMEDI');
    expect(ambiguous.matchedUnitId, isNull);

    final unique = match('FAST Elif Aydin', [flats.first]);
    expect(unique.matchedUnitId, 'unit-4');

    final partial = match('FAST Elif Aydins', [flats.first]);
    expect(partial.status, 'ESLESTIRILEMEDI');
    expect(partial.matchedUnitId, isNull);

    final conflicting = match('FAST Elif Aydin D:6', [flats.first]);
    expect(conflicting.status, 'ESLESTIRILEMEDI');
    expect(conflicting.matchedUnitId, isNull);

    final numbered = match('FAST Elif Aydin D:5', flats);
    expect(numbered.matchedUnitId, 'unit-5');
  });

  // covers: SC-07-02-14
  testWidgets('debtor action does not toggle the selected import row', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Map<String, String> assignments = {};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: [_item()],
            fileName: 'statement.csv',
            onConfirm: (ids, roles) async {
              assignments = roles;
              expect(ids, ['match-5']);
              return true;
            },
            onShowUnmatched: () {},
            loadPayerRoles: (_) async => {'match-5': ReconciliationPayer('OWNER')},
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: 'unit-5',
                  debtorType: 'TENANT',
                  principal: Decimal.parse('2586.45'),
                  delayFee: Decimal.zero,
                  total: Decimal.parse('2586.45'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final action = find.byKey(const Key('import_apply_other_match-5'));
    await tester.ensureVisible(action);
    expect(
      tester
          .getSemantics(action)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('ödeme kiracı borcuna işlenecek'),
      findsOneWidget,
    );
    final confirm = find.textContaining('Seçili Eşleşenleri Onayla');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(assignments, {'match-5': 'TENANT'});
    semantics.dispose();
  });

  // covers: SC-07-02-15
  testWidgets('manual picker shows owner and tenant and suggests the payer', (
    tester,
  ) async {
    final other = FlatPaymentStatus(
      id: 'unit-4',
      block: 'A Blok',
      unitNo: 4,
      residentName: 'Deniz Kaya',
      ownerName: 'Elif Aydın',
      amountDue: Decimal.zero,
      daysOverdue: 0,
      isPaid: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          flats: [other, _flat(5, 'TR110020500305777635000005')],
          item: _item(description: 'FAST Elif Aydin D:5'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:5'), findsOneWidget);
    expect(find.text('Kat maliki: Elif Aydın'), findsNWidgets(2));
    expect(find.text('Sakin: Oya Çelik'), findsOneWidget);
    expect(find.text('Gönderen adıyla eşleşiyor'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Oya Celik');
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:4'), findsNothing);
    expect(find.text('A Blok D:5'), findsOneWidget);
  });
  // covers: SC-07-02-13
  testWidgets(
    'manual picker prefers the virtual IBAN over a conflicting name',
    (tester) async {
      const iban = 'TR110020500305777635000005';
      final other = _flat(6, 'TR110020500305777635000006');
      final target = FlatPaymentStatus(
        id: 'unit-5',
        block: 'A Blok',
        unitNo: 5,
        residentName: 'Oya Çelik',
        ownerName: 'Deniz Kaya',
        virtualIban: iban,
        amountDue: Decimal.zero,
        daysOverdue: 0,
        isPaid: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ManualUnitAssignmentPage(
            flats: [other, target],
            item: _item(description: 'FAST Elif Aydin $iban'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.text('Sanal IBAN ile eşleşiyor');
      expect(badge, findsOneWidget);
      final tile = find.ancestor(of: badge, matching: find.byType(ListTile));
      expect(
        find.descendant(of: tile, matching: find.text('A Blok D:5')),
        findsOneWidget,
      );
      expect(find.text('Gönderen adıyla eşleşiyor'), findsNothing);
    },
  );
  // covers: SC-07-02-15
  testWidgets(
    'manual and automatic matching share compact block and unit hints',
    (tester) async {
      final flats = [
        _flat(4, 'TR110020500305777635000004'),
        _flat(5, 'TR110020500305777635000005'),
      ];
      const description = 'FAST Elif Aydin A-5';
      final match = ReconciliationController.matchTransactionToRoster(
        description: description,
        amount: Decimal.parse('2586.45'),
        date: DateTime(2026, 12, 5),
        rawId: 'compact',
        flatsList: flats,
        processedTransactionIds: {},
      );
      expect(match.matchedUnitId, 'unit-5');
      await tester.pumpWidget(
        MaterialApp(
          home: ManualUnitAssignmentPage(
            flats: flats,
            item: _item(description: description),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.text('Gönderen adıyla eşleşiyor');
      expect(badge, findsOneWidget);
      final tile = find.ancestor(of: badge, matching: find.byType(ListTile));
      expect(
        find.descendant(of: tile, matching: find.text('A Blok D:5')),
        findsOneWidget,
      );
      final title = find.ancestor(of: badge, matching: find.byType(Wrap));
      expect(tester.widget<Wrap>(title).spacing, 8);
    },
  );

  // covers: SC-07-02-15
  testWidgets('manual picker suggests a unique explicit flat number', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          flats: [
            _flat(4, 'TR110020500305777635000004'),
            _flat(5, 'TR110020500305777635000005'),
          ],
          item: _item(
            description: 'FAST Sevgi Sahin DAİRE 5',
            senderName: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final badge = find.text('Daire numarasıyla eşleşiyor');
    expect(badge, findsOneWidget);
    final tile = find.ancestor(of: badge, matching: find.byType(ListTile));
    expect(
      find.descendant(of: tile, matching: find.text('A Blok D:5')),
      findsOneWidget,
    );
  });
}
