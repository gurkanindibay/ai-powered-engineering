@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_unmatched_section.dart';
import 'package:sitepulse/ui/components/profile_role_sheet.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _ClosingYears extends Fake implements FiscalYearRepository {
  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() async => [
    const FiscalYearOverview(
      year: 2026,
      state: 'CLOSING',
      closedMonthCount: 0,
      months: [
        FiscalYearMonth(periodKey: '2026-10', periodId: 'p-10', status: 'OPEN'),
        FiscalYearMonth(periodKey: '2026-11', periodId: 'p-11', status: 'OPEN'),
      ],
    ),
  ];

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) async => CloseEvaluation(
    periodId: 'year-2026',
    periodKey: '2026',
    canClose: true,
    checks: const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ClosingPeriods extends Fake implements PaymentsPhase3Repository {
  @override
  Future<SiteModeStatus> siteMode() async =>
      SiteModeStatus.fromJson({'has_accountant': false, 'simple': false});
}

void main() {
  // covers: SC-11-02-07
  testWidgets('a resident reaches privacy and fault reporting from Profile', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true)
      ..switchSessionRole(UserRole.homeOwner);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: ProfileRoleSheet(controller: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn_profile_privacy')), findsOneWidget);
    expect(find.byKey(const Key('btn_profile_fault_report')), findsOneWidget);
    expect(find.text('Gizlilik ve izinler'), findsOneWidget);
    expect(find.text('Talep / Arıza bildir'), findsOneWidget);
  });

  // covers: SC-07-17-25
  testWidgets('the year page offers closing waiting months one by one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _ClosingYears(),
          periods: _ClosingPeriods(),
          role: UserRole.siteManager,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_waiting_months')), findsOneWidget);
    expect(find.text('Bekleyen 2 ayı sırayla kapat'), findsOneWidget);
  });

  // covers: SC-09-10-30
  testWidgets(
    'unmatched bank rows confirm inline and remember the sender IBAN only when ticked',
    (tester) async {
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      bool? remembered;
      Map<String, String>? assignments;
      controller.setFlatsForTesting([
        FlatPaymentStatus(
          id: 'unit-1',
          block: 'A',
          unitNo: 1,
          residentName: 'Ayşe Kaya',
          amountDue: Decimal.parse('1250.00'),
          daysOverdue: 0,
          isPaid: false,
        ),
      ]);
      final item = ReconciliationQueueItem(
        matchId: 'm-1',
        transaction: BankStatementParsedItem(
          transactionId: 'TX-1',
          date: DateTime(2026, 11, 19),
          amount: Decimal.parse('1250.00'),
          currency: 'TRY',
          description: 'Bilinmeyen gelen havale',
          senderName: 'Ayşe Kaya',
          senderIban: 'TR330006100519786457841326',
        ),
        confidenceScore: 0,
        amountMatchesBalance: false,
        status: 'ESLESTIRILEMEDI',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesUnmatchedSection(
                controller: controller,
                unmatchedItems: [item],
                assign:
                    ({
                      required item,
                      required block,
                      required unitNo,
                      required rememberSenderIban,
                      required debtorAssignments,
                    }) async {
                      remembered = rememberSenderIban;
                      assignments = debtorAssignments;
                      return true;
                    },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('btn_assign_unmatched_m-1')));
      await tester.pumpAndSettle();
      expect(find.text('Manuel Daire Eşleştirme'), findsNothing);
      expect(
        find.byKey(const Key('unmatched_flat_m-1_unit-1')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('unmatched_flat_m-1_unit-1')));
      await tester.pumpAndSettle();
      expect(find.text('Ödeme Eşleştirme Onayı'), findsOneWidget);
      expect(find.byKey(const Key('unmatched_confirm_m-1')), findsOneWidget);
      expect(
        find.byKey(const Key('unmatched_remember_iban_m-1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn_confirm_assignment')), findsOneWidget);
      expect(remembered, isNull);

      await tester.ensureVisible(
        find.byKey(const Key('unmatched_remember_iban_m-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unmatched_remember_iban_m-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('btn_confirm_assignment')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_assignment')));
      await tester.pumpAndSettle();
      expect(remembered, isFalse);
      expect(assignments, isEmpty);
    },
  );
}
