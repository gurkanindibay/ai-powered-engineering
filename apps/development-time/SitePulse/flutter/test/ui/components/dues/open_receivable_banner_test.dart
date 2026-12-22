@Tags(['ui', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/open_receivable_banner.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  group('OpenReceivableBanner', () {
    // covers: SC-02-02-07
    testWidgets('is hidden when there is no older debt', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OpenReceivableBanner(
              summary: ComplexCollectionSummary(
                totalExpected: Decimal.fromInt(3000),
                totalCollected: Decimal.fromInt(1500),
                totalOverdueWithInterest: Decimal.fromInt(1500),
                olderDebtTotal: Decimal.zero,
                overdueUnitsCount: 1,
                totalDebtUnitsCount: 1,
                totalUnitsCount: 2,
              ),
              testIdPrefix: 'cockpit',
            ),
          ),
        ),
      );

      expect(
        find.byKey(const Key('cockpit_total_open_receivable')),
        findsNothing,
      );
      expect(find.byKey(const Key('cockpit_total_debt_units')), findsNothing);
    });

    // covers: SC-02-02-07
    testWidgets('renders open receivable and debtor count when older debt exists', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OpenReceivableBanner(
              summary: ComplexCollectionSummary(
                totalExpected: Decimal.fromInt(9750),
                totalCollected: Decimal.parse('5182.50'),
                totalOverdueWithInterest: Decimal.parse('4567.50'),
                olderDebtTotal: Decimal.fromInt(6550),
                overdueUnitsCount: 3,
                totalDebtUnitsCount: 4,
                totalUnitsCount: 7,
              ),
              testIdPrefix: 'cockpit',
            ),
          ),
        ),
      );

      expect(find.text(AppStrings.openReceivableAllPeriodsLabel), findsOneWidget);
      expect(find.text(AppStrings.debtorUnitsLabel), findsOneWidget);
      expect(find.text(formatTry(Decimal.parse('11117.50'))), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(
        find.text(
          AppStrings.openReceivableIncludesOlderDebt(
            formatTry(Decimal.fromInt(6550)),
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('DashboardController older-debt filtering', () {
    // covers: SC-02-02-07
    test('OVERDUE includes and PAID excludes flats with olderDebt', () {
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);

      controller.setFlatsForTesting([
        FlatPaymentStatus(
          id: 'u-paid-current-old-debt',
          block: 'A Blok',
          unitNo: 3,
          residentName: 'Older Debtor',
          amountDue: Decimal.zero,
          billedAmount: Decimal.fromInt(1500),
          collectedAmount: Decimal.fromInt(1500),
          olderDebt: Decimal.fromInt(1675),
          daysOverdue: 0,
          isPaid: true,
        ),
        FlatPaymentStatus(
          id: 'u-fully-paid',
          block: 'A Blok',
          unitNo: 1,
          residentName: 'Fully Paid',
          amountDue: Decimal.zero,
          billedAmount: Decimal.fromInt(1500),
          collectedAmount: Decimal.fromInt(1500),
          olderDebt: Decimal.zero,
          daysOverdue: 0,
          isPaid: true,
        ),
        FlatPaymentStatus(
          id: 'u-current-overdue',
          block: 'A Blok',
          unitNo: 2,
          residentName: 'Current Debtor',
          amountDue: Decimal.fromInt(1500),
          billedAmount: Decimal.fromInt(1500),
          collectedAmount: Decimal.zero,
          olderDebt: Decimal.zero,
          daysOverdue: 9,
          isPaid: false,
        ),
      ]);

      controller.setFlatFilter('OVERDUE');
      expect(
        controller.flatsList.map((f) => f.id).toList(),
        equals(['u-paid-current-old-debt', 'u-current-overdue']),
      );
      expect(
        controller.currentMonthFlats.map((f) => f.id).toList(),
        equals(['u-paid-current-old-debt', 'u-current-overdue']),
      );

      controller.setFlatFilter('PAID');
      expect(
        controller.flatsList.map((f) => f.id).toList(),
        equals(['u-fully-paid']),
      );
      expect(
        controller.currentMonthFlats.map((f) => f.id).toList(),
        equals(['u-fully-paid']),
      );
    });
  });
}
