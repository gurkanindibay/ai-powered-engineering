@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/presubmit_strings.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_project_wizard_page.dart';
import 'package:sitepulse/ui/features/capital_projects/views/record_disbursement_page.dart';
import 'package:sitepulse/ui/features/finance_operations/site_finance_workflows.dart';
import 'package:sitepulse/ui/features/payments/widgets/collections_workspace_panel.dart';
import 'package:sitepulse/ui/residents/sale_clearance_panel.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakeCollectionsRepo implements PaymentsPhase3Repository {
  @override
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) async =>
      CollectionsWorkspaceData(
        asOfDate: '2026-11-19',
        totalOutstanding: Decimal.parse('1500.00'),
        rows: [
          CollectionsDebtorRow(
            unitId: '5',
            debtorType: 'OWNER',
            unitLabel: 'A Blok D:5',
            blockId: '1',
            blockLabel: 'A Blok',
            residentName: 'Deniz Kaya',
            periods: [
              WorkspacePeriodAmount(
                period: '2026-10',
                outstanding: Decimal.parse('1500.00'),
              ),
            ],
            bucket: '31_60',
            oldestDaysOverdue: 40,
            principalOutstanding: Decimal.parse('1500.00'),
            accruedPenalty: Decimal.zero,
            totalOutstanding: Decimal.parse('1500.00'),
            overdueOutstanding: Decimal.parse('1500.00'),
            planOutstanding: Decimal.parse('1500.00'),
            missingLegalBasisPeriods: const ['2026-10'],
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOwnerlessHeatRepo implements FinanceOperationsRepository {
  const _FakeOwnerlessHeatRepo({this.ownerlessUnitIds = const ['unit-7']});

  final List<String> ownerlessUnitIds;

  @override
  Future<List<FinanceRecord>> heatPeriods() async => const [
        {
          'id': 11,
          'label': 'Kasım 2026',
          'period_start': '2026-11-01',
          'period_end': '2026-11-30',
        },
      ];

  @override
  Future<List<FinanceRecord>> units() async => const [
        {'id': 'unit-7', 'label': 'A Blok D:7'},
      ];

  @override
  Future<FinanceRecord> heatPeriod(int id) async => {
        'id': 11,
        'label': 'Kasım 2026',
        'status': 'DRAFT',
        'total_cost': '7000.00',
        'due_date': '2026-12-10',
        'legal_note': 'Paylaşım kuralı',
        'warning':
            'Kayıtlı malik veya sakini olmayan daireler var: A Blok D:7. Onaylamadan önce bu dairelere malik veya sakin ekleyin.',
        'ownerless_unit_ids': ownerlessUnitIds,
        'shares': const [
          {
            'unit_id': 'unit-7',
            'unit_label': 'A Blok D:7',
            'fixed_amount': '300.00',
            'consumption_amount': '700.00',
            'total_amount': '1000.00',
            'reading_missing': false,
          },
        ],
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('SaleClearance parses sale_month_split with Decimal precision', () {
    final clearance = SaleClearance.fromJson({
      'unit_label': 'A Blok D:4',
      'seller_name': 'Ahmet Yılmaz',
      'open_debt_principal': '1500.00',
      'open_debt_fee': '0.00',
      'open_debt_total': '1500.00',
      'debts': const <Map<String, dynamic>>[],
      'advance': '0.00',
      'upcoming_installments': const <Map<String, dynamic>>[],
      'upcoming_installments_total': '0.00',
      'notice': 'Test',
      'sale_month_split': {
        'period': '2026-11',
        'total_amount': '1500.00',
        'old_owner_amount': '900.00',
        'new_owner_amount': '600.00',
        'old_owner_days': 18,
        'new_owner_days': 12,
      },
    });
    final split = clearance.saleMonthSplit!;
    expect(split.oldOwnerAmount, Decimal.parse('900.00'));
    expect(split.newOwnerAmount, Decimal.parse('600.00'));
    expect(split.oldOwnerDays, 18);
    expect(split.newOwnerDays, 12);
    expect(
      PresubmitStrings.transferSplitAmounts(
        oldOwnerDays: split.oldOwnerDays,
        oldOwnerAmount: '₺900,00',
        newOwnerDays: split.newOwnerDays,
        newOwnerAmount: '₺600,00',
        totalAmount: '₺1.500,00',
      ),
      contains('Eski malik payı (18 gün): ₺900,00'),
    );
  });

  testWidgets('SaleClearancePanel notifies onLoaded with parsed split preview', (tester) async {
    SaleClearance? loaded;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SaleClearancePanel(
              unitId: '4',
              onLoaded: (value) => loaded = value,
              loader: (_, _) async => SaleClearance.fromJson({
                'unit_label': 'A Blok D:4',
                'open_debt_principal': '1500.00',
                'open_debt_fee': '0.00',
                'open_debt_total': '1500.00',
                'debts': const <Map<String, dynamic>>[],
                'advance': '0.00',
                'upcoming_installments': const <Map<String, dynamic>>[],
                'upcoming_installments_total': '0.00',
                'notice': 'Test',
                'sale_month_split': {
                  'period': '2026-11',
                  'total_amount': '1500.00',
                  'old_owner_amount': '900.00',
                  'new_owner_amount': '600.00',
                  'old_owner_days': 18,
                  'new_owner_days': 12,
                },
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loaded?.saleMonthSplit?.oldOwnerAmount, Decimal.parse('900.00'));
    expect(loaded?.saleMonthSplit?.newOwnerAmount, Decimal.parse('600.00'));
  });

  testWidgets('capital project preview displays differing last installment', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: CapitalProjectWizardPage(
          unitCount: 7,
          createCapitalProject: ({
            siteId,
            required title,
            category,
            description,
            required totalBudget,
            allocationBasis,
            targetStartDate,
            targetCompletionDate,
            contractorName,
            contractorTaxNo,
            contractorIban,
            contractAmount,
            installments,
          }) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('3 Taksit'));
    await tester.tap(find.text('3 Taksit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('input_capital_project_budget')),
      '10000,01',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2 × ₺3.333,33, son taksit: ₺3.333,35'),
      findsOneWidget,
    );
  });

  testWidgets('disbursement form shows project balance and excess warning', (tester) async {
    final project = CapitalProjectItem(
      id: 'project-1',
      siteId: 'site-1',
      title: 'Çatı Yenileme',
      category: 'ROOF',
      totalBudget: Decimal.parse('10000.00'),
      allocationBasis: 'EQUAL_PER_UNIT',
      collectedAmount: Decimal.parse('476.19'),
      disbursedAmount: Decimal.parse('100.00'),
      remainingFundBalance: Decimal.parse('376.19'),
      status: 'ACTIVE',
      targetStartDate: DateTime(2026, 11, 1),
      installmentsCount: 3,
      totalUnitsCount: 7,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: RecordDisbursementModal(
            activeProject: project,
            projectId: project.id,
            recordCapitalDisbursement: (_, {
              required milestoneName,
              invoiceNumber,
              required amount,
              disbursementDate,
              required recipientName,
              required recipientIban,
              paymentReference,
              disbursementMethod,
              notes,
            }) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Bu projede kullanılabilir bakiye: ₺376,19'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('input_disbursement_amount')),
      '500',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Girilen tutar proje bakiyesini ₺123,81 aşıyor.'),
      findsOneWidget,
    );
  });

  testWidgets('collections workspace warns about missing legal basis before opening case', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CollectionsWorkspacePanel(repository: _FakeCollectionsRepo()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(PresubmitStrings.missingLegalBasisBadge), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_collections_legal_5_owner')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-10'), findsWidgets);
    expect(find.textContaining('hukuki dayanak eksik'), findsWidgets);
  });

  testWidgets('heat approval is disabled for ownerless flat and links to unit', (tester) async {
    String? openedUnitId;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showHeatPeriods(
                context,
                _FakeOwnerlessHeatRepo(),
                onOpenResidents: ({unitId}) => openedUnitId = unitId,
              ),
              child: const Text('Open heat'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open heat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finance_ops_heat_11')));
    await tester.pumpAndSettle();
    final approveBtn = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('finance_ops_heat_approve')),
    );
    expect(approveBtn.onPressed, isNull);
    expect(
      find.byKey(const Key('finance_ops_heat_warning')),
      findsOneWidget,
    );
    expect(find.text(PresubmitStrings.heatGoToUnitForOwner), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('finance_ops_heat_open_residents')),
    );
    await tester.pumpAndSettle();
    expect(openedUnitId, 'unit-7');
  });

  testWidgets('heat approval shows flat count when multiple flats lack an owner', (tester) async {
    String? openedUnitId;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showHeatPeriods(
                context,
                const _FakeOwnerlessHeatRepo(
                  ownerlessUnitIds: ['unit-7', 'unit-8', 'unit-9'],
                ),
                onOpenResidents: ({unitId}) => openedUnitId = unitId,
              ),
              child: const Text('Open heat'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open heat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finance_ops_heat_11')));
    await tester.pumpAndSettle();
    expect(
      find.text('Malik eklemek için daireye git (3 daire)'),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('finance_ops_heat_open_residents')),
    );
    await tester.pumpAndSettle();
    expect(openedUnitId, 'unit-7');
  });
}
