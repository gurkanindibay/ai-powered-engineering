@Tags(['finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/resident_self_service.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakePhase2Repository extends Fake implements PaymentsPhase2Repository {
  final ResidentStatement _statement;
  _FakePhase2Repository(this._statement);

  @override
  Future<ResidentStatement> statement(String unitId) async => _statement;
}

class _FakePhase3Repository extends Fake implements PaymentsPhase3Repository {}

ResidentStatement _buildStatement({
  required List<StatementOpenItem> openItems,
  Decimal? advanceBalance,
  List<StatementReceipt> receipts = const [],
}) {
  final advance = advanceBalance ?? Decimal.zero;
  final total = openItems.fold(
    Decimal.zero,
    (sum, item) => sum + item.totalOutstanding,
  );
  return ResidentStatement(
    unitId: '5',
    unitLabel: 'A Blok D:5',
    asOf: DateTime(2026, 11, 8),
    debtors: [
      StatementDebtor(
        debtorType: 'OWNER',
        name: 'Ayşe Demir',
        liablePersonId: 12,
        currentDue: Decimal.zero,
        overdue1To30: total,
        overdue31To60: Decimal.zero,
        overdue61To90: Decimal.zero,
        overdue90Plus: Decimal.zero,
        principalOutstanding: total,
        penaltyOutstanding: Decimal.zero,
        totalOutstanding: total,
        advanceBalance: advance,
        heldAdvanceBalance: Decimal.zero,
        openItems: openItems,
        jointlyLiableTotal: Decimal.zero,
        jointlyLiableOpenItems: const [],
      ),
    ],
    receipts: receipts,
  );
}

StatementOpenItem _openItem() => StatementOpenItem(
  dueId: '42',
  period: 'Ekim 2026',
  expenseType: 'OPERATIONAL_DUES',
  dueDate: DateTime(2026, 10, 15),
  daysOverdue: 24,
  principalOutstanding: Decimal.parse('1250.00'),
  penaltyOutstanding: Decimal.zero,
  totalOutstanding: Decimal.parse('1250.00'),
  operatingBudgetId: null,
  limitationWarning: false,
);

StatementReceipt _receipt() => StatementReceipt(
  receiptNumber: 'TAH-2026-000555',
  receiptType: 'COLLECTION',
  issuedAt: DateTime(2026, 10, 20, 14, 30),
  payerRole: 'OWNER',
  paymentChannel: 'BANK_TRANSFER',
  totalAmount: Decimal.parse('900.00'),
  reversed: false,
);

void _assertNoResidentSelfServiceCopy() {
  const forbiddenStrings = [
    'Açık borcunuz yok.',
    'Kartımı otomatik ödeme için kaydet',
    'Avansımı diğer hesaba aktar',
    'Ödenecek borçları seçin',
    'Otomatik ödeme',
    'Gizlilik ve izinler',
  ];
  for (final text in forbiddenStrings) {
    expect(find.textContaining(text), findsNothing, reason: 'Unexpected resident copy: $text');
  }
}

void main() {
  group('ResidentStatementPage managerView', () {
    // covers: SC-11-05-06
    testWidgets(
      'hides resident self-service and shows clean guidance when unit has no open items',
      (tester) async {
        final statement = _buildStatement(
          openItems: const [],
          receipts: [_receipt()],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ResidentStatementPage(
              unitId: '5',
              subtitle: 'A Blok D:5',
              managerView: true,
              repository: _FakePhase2Repository(statement),
            ),
          ),
        );
        await tester.pumpAndSettle();

        _assertNoResidentSelfServiceCopy();
        expect(find.byKey(const Key('statement_manager_summary')), findsOneWidget);
        expect(find.text('Açık borç yok'), findsOneWidget);
        expect(find.text('Bu daire için açık borç bulunmuyor.'), findsOneWidget);
        expect(find.textContaining('TAH-2026-000555'), findsOneWidget);
      },
    );

    testWidgets(
      'hides resident self-service (including virman) and keeps receipts when open items and advance exist',
      (tester) async {
        final statement = _buildStatement(
          openItems: [_openItem()],
          advanceBalance: Decimal.parse('300.00'),
          receipts: [_receipt()],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ResidentStatementPage(
              unitId: '5',
              subtitle: 'A Blok D:5',
              managerView: true,
              repository: _FakePhase2Repository(statement),
            ),
          ),
        );
        await tester.pumpAndSettle();

        _assertNoResidentSelfServiceCopy();
        expect(find.byKey(const Key('statement_manager_summary')), findsOneWidget);
        expect(find.text('Yönetici görünümü'), findsOneWidget);
        expect(
          find.textContaining('Bu ekstre yönetici incelemesi içindir.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('designate_42')), findsNothing);
        expect(find.byKey(const Key('dispute_42')), findsNothing);
        expect(find.byKey(const Key('virman_request_owner')), findsNothing);
        expect(find.text('Avans bakiyesi'), findsOneWidget);
        expect(find.text('₺300,00'), findsOneWidget);
        expect(find.textContaining('TAH-2026-000555'), findsOneWidget);
      },
    );
  });

  group('StatementSelfService dispute button layout and actions', () {
    for (final width in [360.0, 900.0]) {
      testWidgets(
        'renders visible İtiraz et label without overflow and handles select + dispute at ${width.toInt()}px',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final item = _openItem();
          final statement = _buildStatement(openItems: [item]);

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.screenGutter),
                  child: StatementSelfService(
                    unitId: '5',
                    statement: statement,
                    onChanged: () {},
                    repository: _FakePhase3Repository(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          final disputeBtn = find.byKey(const Key('dispute_42'));
          expect(disputeBtn, findsOneWidget);
          expect(
            find.descendant(of: disputeBtn, matching: find.text('İtiraz et')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('designate_42')));
          await tester.pump();
          expect(
            find.text('Seçilenleri öde · ${formatTry(item.totalOutstanding)}'),
            findsOneWidget,
          );

          await tester.tap(disputeBtn);
          await tester.pumpAndSettle();
          expect(find.text('Borca itiraz et'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
