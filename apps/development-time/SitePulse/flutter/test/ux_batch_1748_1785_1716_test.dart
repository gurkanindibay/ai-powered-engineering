@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/dues/dues_period_figures.dart';
import 'package:sitepulse/ui/components/manager_setup_checklist.dart';
import 'package:sitepulse/ui/payments/finance/ledger_workflows.dart';
import 'package:sitepulse/ui/residents/person_import_page.dart';
import 'package:sitepulse/ui/residents/sp_person_card.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _JournalRepo implements PaymentsPhase3Repository {
  @override
  Future<List<FinanceJournalEntry>> journalEntries({
    DateTime? from,
    DateTime? to,
  }) async => [
    (
      id: 'j1',
      date: '2026-11-19',
      source: 'PENALTY',
      reference: '21',
      description: 'Gecikme tazminatı · 21',
      unitId: 'u1',
      unitLabel: 'A Blok D:1',
      lines: [
        (
          code: '120',
          name: 'Aidat alacakları',
          debit: Decimal.fromInt(50),
          credit: Decimal.zero,
        ),
        (
          code: '649',
          name: 'Gecikme tazminatı geliri',
          debit: Decimal.zero,
          credit: Decimal.fromInt(50),
        ),
      ],
    ),
    (
      id: 'j2',
      date: '2026-11-20',
      source: 'ACCRUAL',
      reference: '22',
      description: 'Kasım aidatı',
      unitId: 'u2',
      unitLabel: 'A Blok D:2',
      lines: [
        (
          code: '120',
          name: 'Aidat alacakları',
          debit: Decimal.fromInt(1000),
          credit: Decimal.zero,
        ),
        (
          code: '600',
          name: 'Aidat geliri',
          debit: Decimal.zero,
          credit: Decimal.fromInt(1000),
        ),
      ],
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('journal formats Turkish dates, strips trailing IDs, and filters by flat', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LedgerWorkflowActions(
              repository: _JournalRepo(),
              canManage: false,
              refreshLedger: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_journal')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.text('Gecikme tazminatı'),
      ),
      findsOneWidget,
    );
    expect(find.text('Gecikme tazminatı · 21'), findsNothing);
    expect(find.textContaining('19.11.2026'), findsOneWidget);
    expect(find.textContaining('2026-11-19'), findsNothing);

    await tester.tap(find.byKey(const Key('finance_journal_unit_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A Blok D:1').last);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.text('Gecikme tazminatı'),
      ),
      findsOneWidget,
    );
    expect(find.text('Kasım aidatı'), findsNothing);
  });

  testWidgets('setup checklist renders all four steps and invokes callbacks', (
    tester,
  ) async {
    var houseTypesTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManagerSetupChecklist(
            hasHouseTypes: false,
            hasUnits: false,
            hasResidents: false,
            hasFirstAccrual: false,
            onManageHouseTypesTap: () => houseTypesTapped = true,
          ),
        ),
      ),
    );
    expect(find.text('Başlangıç kurulumu (0/4)'), findsOneWidget);
    expect(find.text('1. Daire tiplerini tanımlayın'), findsOneWidget);
    expect(find.text('2. Blok ve daireleri ekleyin'), findsOneWidget);
    expect(find.text('3. Malik ve sakinleri içe aktarın'), findsOneWidget);
    expect(find.text('4. İlk aidat tahakkukunu başlatın'), findsOneWidget);

    await tester.tap(find.byKey(const Key('setup_step_house_types')));
    expect(houseTypesTapped, isTrue);
  });

  testWidgets('person import shows upfront account notice and Turkish labels', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PersonImportPage()));
    expect(find.byKey(const Key('person_import_account_notice')), findsOneWidget);
    expect(find.textContaining('etkinleştirme bağlantısı'), findsWidgets);
    expect(find.textContaining('Malik Ad Soyad'), findsWidgets);
  });

  testWidgets('person card accessibility label is in Turkish', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpPersonCard(
            id: 'sp_person_result_1',
            person: PersonSummary.fromJson({
              'person_id': 1,
              'full_name': 'Ali Koç',
              'email': 'ali@ornek.com',
              'phone': '05321112233',
              'role': 'OWNER',
              'owned_units': 1,
              'occupied_units': 1,
              'login': 'ACTIVE',
            }),
            onTap: () {},
          ),
        ),
      ),
    );
    expect(find.text('Ali Koç'), findsOneWidget);
    if (kE2E) {
      expect(find.bySemanticsLabel('Ali Koç kişisini aç'), findsOneWidget);
      expect(find.bySemanticsLabel('Open Ali Koç'), findsNothing);
    }
    handle.dispose();
  });

  testWidgets('period figures use Turkish comma decimal percentage', (
    tester,
  ) async {
    final period = DuesPeriodItem.fromJson({
      'id': 'p1',
      'site_id': 's1',
      'period_name': 'Kasım 2026',
      'due_date': '2026-11-15',
      'status': 'ACTIVE',
    });
    final figures = DuesPeriodCollection.fromJson({
      'period_id': 'p1',
      'accrued': '1000.00',
      'collected_by_close': '462.00',
      'collected_after_close': '0.00',
      'late_fees_after_close': '0.00',
      'corrections_after_close': '0.00',
      'current_outstanding': '538.00',
      'units_owing': 1,
      'collected_percent': '46.2',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => buildPeriodFigures(context, period, figures, null),
          ),
        ),
      ),
    );
    expect(find.text('%46,2'), findsOneWidget);
    expect(find.text('%46.2'), findsNothing);
  });
}
