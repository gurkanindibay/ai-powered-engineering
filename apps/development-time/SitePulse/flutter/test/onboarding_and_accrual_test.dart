@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/components/dues/dues_month_summary_card.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

import 'test_fixtures.dart';

class _Opening extends Fake implements OpeningBalanceRepository {
  @override
  Future<OpeningBalances> load() async => OpeningBalances(
    draft: OpeningDraft(
      openingDate: DateTime(2026, 11, 1),
      cash: Decimal.zero,
      bank: Decimal.zero,
      reserve: Decimal.zero,
      vendorPayables: Decimal.zero,
      lines: const [],
    ),
    confirmed: true,
  );
}

void main() {
  // covers: SC-07-28-20
  test('an opening refusal names the flat that has no owner', () {
    expect(
      AppStrings.localizedErrorMessage(
        null,
        fallback: 'Flat A Blok D:2 has no matching owner on record',
      ),
      'A Blok D:2 dairesinde kayıtlı kat maliki yok. '
      'Önce malik ve sakinleri ekleyin.',
    );
  });

  // covers: SC-07-07-10
  testWidgets('bulk accrual starts at the first month after the opening date', (
    tester,
  ) async {
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..setSelectedDuesMonthForTesting('Ekim 2026');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAccrueDuesDialog(
              context,
              controller,
              openings: _Opening(),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Kasım 2026'), findsOneWidget);
    expect(find.byKey(const Key('accrual_dialog_first_month')), findsOneWidget);
    expect(firstBillableMonth(DateTime(2026, 11, 15)), DateTime(2026, 12));
  });

  // covers: SC-07-28-21
  testWidgets('the setup checklist stays while only opening debts exist', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..setDuesPeriodsForTesting(const [])
      ..setSelectedDuesMonth('Ekim 2026');
    addTearDown(controller.dispose);
    expect(controller.collectionSummary.totalExpected > Decimal.zero, isTrue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ManagerCockpitView(
              controller: controller,
              onAddResidentTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('setup_step_first_accrual')), findsOneWidget);
  });

  // covers: SC-07-28-22
  testWidgets('a never billed site does not read as having no debt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuesMonthSummaryCard(
            summary: ComplexCollectionSummary(),
            selectedMonth: '',
            nothingBilled: true,
          ),
        ),
      ),
    );

    expect(find.text('Henüz tahakkuk yok'), findsOneWidget);
    expect(find.textContaining('Güncel'), findsNothing);
  });
}
