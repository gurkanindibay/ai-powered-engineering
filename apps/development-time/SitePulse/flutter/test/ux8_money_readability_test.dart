@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/accountant/accountant_board_widgets.dart';
import 'package:sitepulse/ui/components/dues/auditor_finding_page.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/site_admin_dialogs.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse/ui/payments/widgets/finance_hub_collections_cards.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

Decimal _d(String value) => Decimal.parse(value);

TenantSiteItem _tenantSite({
  required String id,
  required String name,
  required String city,
  required String adminName,
  required String adminEmail,
  required bool empty,
}) => TenantSiteItem(
  id: id,
  name: name,
  city: city,
  address: '',
  status: 'ACTIVE',
  planType: 'STANDARD',
  totalUnits: empty ? 0 : 8,
  monthlyCollectionVolume: empty ? Decimal.zero : _d('5000.00'),
  collectedAmount: empty ? Decimal.zero : _d('2000.00'),
  overdueAmount: empty ? Decimal.zero : _d('10500.00'),
  adminName: adminName,
  adminEmail: adminEmail,
  adminPhone: '',
);

class _PendingStatements implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async =>
      ResidentStatement.fromJson({
        'unit_id': unitId,
        'unit_label': 'A Blok D:5',
        'as_of': '2026-10-31',
        'debtors': const <Map<String, dynamic>>[],
        'receipts': const <Map<String, dynamic>>[],
        'pending_changes': [
          {
            'id': 7,
            'kind': 'PENALTY_WAIVER',
            'period': '2026-10',
            'debtor_type': 'OWNER',
            'amount': '40.00',
            'reason': 'Goodwill',
            'estimated_reduction': '40.00',
          },
          {
            'id': 3,
            'kind': 'CREDIT_NOTE',
            'period': '2026-10',
            'debtor_type': 'OWNER',
            'amount': '20.00',
            'reason': 'Billing error',
            'estimated_reduction': '20.00',
          },
        ],
        'pending_total_after': '60.00',
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-03-06-04
  testWidgets(
    'platform admin opens overdue money per site and labels zero cards',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 1400);
      addTearDown(tester.view.reset);
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      controller.setSaasSitesForTesting([
        _tenantSite(
          id: '1',
          name: 'Gecikmiş Sitesi',
          city: 'İstanbul',
          adminName: 'Ayşe',
          adminEmail: 'a@example.com',
          empty: false,
        ),
        _tenantSite(
          id: '2',
          name: 'Yeni Sitesi',
          city: 'İzmir',
          adminName: 'Deniz',
          adminEmail: 'd@example.com',
          empty: true,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Henüz tahakkuk yok'), findsOneWidget);
      expect(
        find.textContaining(
          'Tahakkuk ₺5.000,00 • Tahsilat ₺2.000,00 • Gecikmiş ₺10.500,00',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('saas_overdue_kpi')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('saas_overdue_site_1')), findsOneWidget);
      expect(find.textContaining('Açık alacak: ₺10.500,00'), findsOneWidget);
    },
  );

  // covers: SC-03-06-04
  testWidgets('site edit header repeats the site totals', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1200);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    final site = _tenantSite(
      id: '1',
      name: 'Akasya',
      city: 'İstanbul',
      adminName: 'Ayşe',
      adminEmail: 'a@example.com',
      empty: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showEditSiteDialog(context, controller, site),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('edit_site_totals')), findsOneWidget);
    expect(
      find.textContaining(
        'Daire: 8 · Tahakkuk: ₺5.000,00 · Tahsilat: ₺2.000,00 · Gecikmiş: ₺10.500,00',
      ),
      findsOneWidget,
    );
  });

  // covers: SC-07-25-29
  testWidgets(
    'auditor finding form shows the month totals to confirm against',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AuditorFindingPage(
            periodName: 'Ekim 2026',
            totals: 'Tahakkuk: ₺1.500,00 · Tahsilat: ₺500,00 · Açık: ₺1.000,00',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Tahakkuk: ₺1.500,00 · Tahsilat: ₺500,00 · Açık: ₺1.000,00'),
        findsOneWidget,
      );
    },
  );

  // covers: SC-09-03-92
  testWidgets(
    'flat statement lists pending changes and the total after approval',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: '5',
            subtitle: 'A Blok D:5',
            repository: _PendingStatements(),
            staffView: true,
            readOnlyRole: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('statement_pending_changes')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Gecikme muafiyeti · 2026-10: ₺40,00'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Alacak dekontu · 2026-10: ₺20,00'),
        findsOneWidget,
      );
      expect(
        find.text('Onay sonrası toplam (en fazla): ₺60,00'),
        findsOneWidget,
      );
    },
  );

  // covers: SC-11-10-02
  testWidgets('pending payment plan flags a changed debt before approval', (
    tester,
  ) async {
    final plan = PlanItem.fromJson({
      'id': 7,
      'unit_label': 'A Blok D:2',
      'debtor_type': 'OWNER',
      'debtor_name': 'Ali Veli',
      'status': 'PENDING',
      'total_amount': '3122.50',
      'paid': '0.00',
      'current_debt': '3022.50',
      'installments': const <Map<String, dynamic>>[],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PaymentPlanCard(
              plan: plan,
              statusTone: SpTone.warning,
              installmentTone: (_) => SpTone.neutral,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('plan_debt_changed_7')), findsOneWidget);
    expect(find.textContaining('güncel açık borç ₺3.022,50'), findsOneWidget);
  });

  // covers: SC-07-18-30
  testWidgets('accountant board summary breaks open debt down by month', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantBoardSummary(
              rows: [
                AccountantBoardRow(
                  siteId: '1',
                  siteName: 'Akasya',
                  checklistStatus: AccountantChecklistStatus.ready,
                  outstanding: _d('300.00'),
                  openByMonth: {
                    '2026-10': _d('100.00'),
                    '2026-11': _d('200.00'),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('accountant_total_open_by_month')),
      findsOneWidget,
    );
    expect(
      find.textContaining('2026-10: ₺100,00 · 2026-11: ₺200,00'),
      findsOneWidget,
    );
  });
}
