import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse/ui/components/resident_capital_project_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  CapitalProjectItem project({String id = 'project-1'}) => CapitalProjectItem(
    id: id,
    siteId: 'site-1',
    title: 'Çatı Yalıtımı',
    category: 'ROOF_FACADE',
    description: 'A Blok çatı yenilemesi',
    totalBudget: Decimal.parse('42000.00'),
    allocationBasis: 'BY_LAND_SHARE',
    targetStartDate: DateTime(2026, 11),
    contractorName: 'Atlas Çatı Sistemleri',
    contractAmount: Decimal.parse('42000.00'),
    status: 'ACTIVE',
    collectedAmount: Decimal.parse('21000.00'),
    disbursedAmount: Decimal.zero,
    remainingFundBalance: Decimal.parse('21000.00'),
    totalUnitsCount: 12,
    installmentsCount: 2,
  );

  testWidgets('tenant guidance shows active projects and statutory text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TenantCapitalProjectsGuidance(projects: [project()]),
        ),
      ),
    );

    expect(find.text('Çatı Yalıtımı'), findsOneWidget);
    expect(find.text('Kat Maliki Sorumluluğunda'), findsOneWidget);
    expect(find.text(TenantCapitalProjectsGuidance.guidance), findsOneWidget);
  });

  testWidgets('project detail action is disabled while details load', (
    tester,
  ) async {
    final dues = DuesLiability(
      id: 'due-1',
      unitId: 'unit-1',
      period: 'Taksit 1',
      principalAmount: Decimal.parse('21000.00'),
      delayPenalty: Decimal.zero,
      totalAmount: Decimal.parse('21000.00'),
      dueDate: DateTime(2026, 11, 30),
      status: DebtStatus.pending,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HeroBalanceCard(
            dues: dues,
            siteName: 'Begonya Sitesi',
            unitName: 'A Blok D:14',
            isOffline: false,
            onPayPressed: () {},
            onDetailPressed: () {},
            capitalDues: [
              CapitalDuesSummary(
                projectId: 'project-1',
                projectTitle: 'Çatı Yalıtımı',
                outstandingBalance: Decimal.parse('21000.00'),
              ),
            ],
            onCapitalProjectPressed: (_) {},
            isLoadingCapitalProjectDetails: true,
          ),
        ),
      ),
    );

    final detailButton = tester.widget<TextButton>(
      find.byKey(const Key('capital_project_detail_project-1')),
    );
    expect(detailButton.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  // covers: SC-10-06-05, SC-10-06-06
  // covers: SC-10-06-07
  testWidgets('a paid installment keeps the amount that was charged', (
    tester,
  ) async {
    final current = project();
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentCapitalProjectDetailsPage(
          details: ResidentCapitalProjectDetails(
            project: current,
            installments: [
              CapitalProjectInstallmentItem(
                id: 'installment-1',
                projectId: current.id,
                installmentNumber: 1,
                totalInstallments: 2,
                dueDate: DateTime(2026, 11, 30),
                installmentBudget: Decimal.parse('21000.00'),
                percentage: Decimal.parse('50.00'),
                isAccrued: true,
              ),
            ],
          ),
          outstandingBalance: Decimal.zero,
          flatDues: [
            DuesLiability(
              id: 'due-1',
              unitId: 'unit-1',
              period: '${current.title}: Taksit 1/2',
              principalAmount: Decimal.parse('5000.00'),
              delayPenalty: Decimal.zero,
              totalAmount: Decimal.zero,
              dueDate: DateTime(2026, 11, 30),
              status: DebtStatus.paid,
            ),
          ],
        ),
      ),
    );

    final tile = find.byKey(const Key('resident_capital_installment_1'));
    expect(
      find.descendant(of: tile, matching: find.textContaining('5.000,00')),
      findsOneWidget,
    );
  });

  testWidgets(
    'owner project detail shows contractor and installment schedule',
    (tester) async {
      final current = project();
      final details = ResidentCapitalProjectDetails(
        project: current,
        installments: [
          CapitalProjectInstallmentItem(
            id: 'installment-1',
            projectId: current.id,
            installmentNumber: 1,
            totalInstallments: 2,
            dueDate: DateTime(2026, 11, 30),
            installmentBudget: Decimal.parse('21000.00'),
            percentage: Decimal.parse('50.00'),
            isAccrued: true,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentCapitalProjectDetailsPage(
            details: details,
            outstandingBalance: Decimal.parse('5000.00'),
            flatDues: [
              DuesLiability(
                id: 'due-1',
                unitId: 'unit-1',
                period: '${current.title}: Taksit 1/2',
                principalAmount: Decimal.parse('5000.00'),
                delayPenalty: Decimal.zero,
                totalAmount: Decimal.parse('5000.00'),
                dueDate: DateTime(2026, 11, 30),
                status: DebtStatus.overdue,
              ),
            ],
            // The payment on the statement screen settled the installment.
            onPay: () async => (
              outstandingBalance: Decimal.zero,
              flatDues: const <DuesLiability>[],
            ),
          ),
        ),
      );

      expect(find.text('Atlas Çatı Sistemleri'), findsOneWidget);
      expect(find.text('1. Taksit'), findsOneWidget);
      // The flat's own share and status, never the site-wide installment.
      expect(find.textContaining('30.11.2026'), findsOneWidget);
      expect(find.textContaining('5.000'), findsWidgets);
      expect(find.textContaining('21.000'), findsNothing);
      expect(find.text('Vadesi geçti'), findsOneWidget);
      expect(
        find.byKey(const Key('resident_capital_project_pay')),
        findsOneWidget,
      );

      // The screen reloads after a payment.
      final pay = find.byKey(const Key('resident_capital_project_pay'));
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.text('Vadesi geçti'), findsNothing);
      expect(pay, findsNothing);
    },
  );

  testWidgets(
    'shows flat total share, unaccrued estimate, and preselects due on pay',
    (tester) async {
      final current = project();
      String? paidDueId;
      final details = ResidentCapitalProjectDetails(
        project: current,
        installments: [
          CapitalProjectInstallmentItem(
            id: 'installment-1',
            projectId: current.id,
            installmentNumber: 1,
            totalInstallments: 2,
            dueDate: DateTime(2026, 11, 30),
            installmentBudget: Decimal.parse('21000.00'),
            percentage: Decimal.parse('50.00'),
            isAccrued: true,
          ),
          CapitalProjectInstallmentItem(
            id: 'installment-2',
            projectId: current.id,
            installmentNumber: 2,
            totalInstallments: 2,
            dueDate: DateTime(2026, 12, 30),
            installmentBudget: Decimal.parse('21000.00'),
            percentage: Decimal.parse('50.00'),
            isAccrued: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentCapitalProjectDetailsPage(
            details: details,
            outstandingBalance: Decimal.parse('5000.00'),
            flatDues: [
              DuesLiability(
                id: 'due-cap-1',
                unitId: 'unit-1',
                period: '${current.title}: Taksit 1/2',
                principalAmount: Decimal.parse('5000.00'),
                delayPenalty: Decimal.zero,
                totalAmount: Decimal.parse('5000.00'),
                dueDate: DateTime(2026, 11, 30),
                status: DebtStatus.overdue,
              ),
            ],
            onPayInstallment: (dueId) async {
              paidDueId = dueId;
              return (
                outstandingBalance: Decimal.parse('5000.00'),
                flatDues: const <DuesLiability>[],
              );
            },
          ),
        ),
      );

      expect(find.text('Dairenizin Toplam Payı'), findsOneWidget);
      // #1999: what is still to come is not hidden behind the accrued balance.
      // covers: SC-10-06-09
      expect(find.text('Ödenmemiş taksit borcu'), findsOneWidget);
      expect(find.text('Tahakkuk Eden Borç'), findsOneWidget);
      // covers: SC-10-06-10
      expect(
        find.textContaining(
          'tahakkuk eden taksit borcu (₺5.000,00) üzerinden hesaplandı',
        ),
        findsOneWidget,
      );
      expect(find.text('₺10.000,00'), findsNWidgets(2));
      expect(find.text('Tahmini ₺5.000,00'), findsOneWidget);

      final pay = find.byKey(const Key('resident_capital_project_pay'));
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(paidDueId, 'due-cap-1');
    },
  );

  testWidgets(
    'uses installment budgets for unequal installments even when percentages are equal',
    (tester) async {
      final unequalProject = CapitalProjectItem(
        id: 'project-unequal',
        siteId: 'site-1',
        title: 'Asansör Yenileme',
        category: 'ELEVATOR',
        totalBudget: Decimal.parse('105000.00'),
        allocationBasis: 'EQUAL',
        targetStartDate: DateTime(2026, 11),
        status: 'ACTIVE',
        collectedAmount: Decimal.parse('35000.00'),
        disbursedAmount: Decimal.zero,
        remainingFundBalance: Decimal.parse('35000.00'),
        totalUnitsCount: 7,
        installmentsCount: 2,
      );
      final details = ResidentCapitalProjectDetails(
        project: unequalProject,
        installments: [
          CapitalProjectInstallmentItem(
            id: 'inst-1',
            projectId: unequalProject.id,
            installmentNumber: 1,
            totalInstallments: 2,
            dueDate: DateTime(2026, 11, 30),
            installmentBudget: Decimal.parse('35000.00'),
            percentage: Decimal.parse('50.00'),
            isAccrued: true,
          ),
          CapitalProjectInstallmentItem(
            id: 'inst-2',
            projectId: unequalProject.id,
            installmentNumber: 2,
            totalInstallments: 2,
            dueDate: DateTime(2026, 12, 30),
            installmentBudget: Decimal.parse('70000.00'),
            percentage: Decimal.parse('50.00'),
            isAccrued: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentCapitalProjectDetailsPage(
            details: details,
            outstandingBalance: Decimal.parse('5000.00'),
            flatDues: [
              DuesLiability(
                id: 'due-u1',
                unitId: 'unit-1',
                period: '${unequalProject.title}: Taksit 1/2',
                principalAmount: Decimal.parse('5000.00'),
                delayPenalty: Decimal.zero,
                totalAmount: Decimal.parse('5000.00'),
                dueDate: DateTime(2026, 11, 30),
                status: DebtStatus.pending,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Dairenizin Toplam Payı'), findsOneWidget);
      expect(find.text('₺15.000,00'), findsNWidgets(2));
      expect(find.text('Tahmini ₺10.000,00'), findsOneWidget);
    },
  );

  testWidgets(
    'uses installment budgets for three installments with rounded percentages',
    (tester) async {
      final threeInstProject = CapitalProjectItem(
        id: 'project-3',
        siteId: 'site-1',
        title: 'Dış Cephe Boya',
        category: 'ROOF_FACADE',
        totalBudget: Decimal.parse('30000.00'),
        allocationBasis: 'BY_LAND_SHARE',
        targetStartDate: DateTime(2026, 11),
        status: 'ACTIVE',
        collectedAmount: Decimal.parse('10000.00'),
        disbursedAmount: Decimal.zero,
        remainingFundBalance: Decimal.parse('10000.00'),
        totalUnitsCount: 6,
        installmentsCount: 3,
      );
      final details = ResidentCapitalProjectDetails(
        project: threeInstProject,
        installments: [
          CapitalProjectInstallmentItem(
            id: 'inst-3-1',
            projectId: threeInstProject.id,
            installmentNumber: 1,
            totalInstallments: 3,
            dueDate: DateTime(2026, 11, 30),
            installmentBudget: Decimal.parse('10000.00'),
            percentage: Decimal.parse('33.33'),
            isAccrued: true,
          ),
          CapitalProjectInstallmentItem(
            id: 'inst-3-2',
            projectId: threeInstProject.id,
            installmentNumber: 2,
            totalInstallments: 3,
            dueDate: DateTime(2026, 12, 30),
            installmentBudget: Decimal.parse('10000.00'),
            percentage: Decimal.parse('33.33'),
            isAccrued: false,
          ),
          CapitalProjectInstallmentItem(
            id: 'inst-3-3',
            projectId: threeInstProject.id,
            installmentNumber: 3,
            totalInstallments: 3,
            dueDate: DateTime(2027, 1, 30),
            installmentBudget: Decimal.parse('10000.00'),
            percentage: Decimal.parse('33.34'),
            isAccrued: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentCapitalProjectDetailsPage(
            details: details,
            outstandingBalance: Decimal.parse('5000.00'),
            flatDues: [
              DuesLiability(
                id: 'due-3-1',
                unitId: 'unit-1',
                period: '${threeInstProject.title}: Taksit 1/3',
                principalAmount: Decimal.parse('5000.00'),
                delayPenalty: Decimal.zero,
                totalAmount: Decimal.parse('5000.00'),
                dueDate: DateTime(2026, 11, 30),
                status: DebtStatus.pending,
              ),
            ],
          ),
        ),
      );

      expect(find.text('₺15.000,00'), findsNWidgets(2));
      expect(find.text('Tahmini ₺5.000,00'), findsNWidgets(2));
    },
  );
}
