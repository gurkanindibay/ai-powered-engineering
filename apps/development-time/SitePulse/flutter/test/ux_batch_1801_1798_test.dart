@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_project_wizard_page.dart';
import 'package:sitepulse/ui/features/capital_projects/views/record_disbursement_page.dart';
import 'package:sitepulse/ui/features/capital_projects/widgets/capital_projects_subtab_content.dart';
import 'package:sitepulse/ui/features/capital_projects/widgets/capital_projects_widgets.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

void main() {
  group('#1801 capital project UX', () {
    test('formatCapitalInstallmentAccrualToast formats raw decimal amount as TRY', () {
      final legacy = formatCapitalInstallmentAccrualToast(
        {'message': '₺35000.00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.'},
        installmentNumber: 2,
        budget: Decimal.parse('35000.00'),
      );
      expect(legacy, '₺35.000,00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.');

      final noSymbol = formatCapitalInstallmentAccrualToast(
        {'message': '35.000,00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.'},
        installmentNumber: 2,
        budget: Decimal.parse('35000.00'),
      );
      expect(noSymbol, '₺35.000,00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.');

      final alreadyFormatted = formatCapitalInstallmentAccrualToast(
        {'message': '₺35.000,00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.'},
        installmentNumber: 2,
        budget: Decimal.parse('35000.00'),
      );
      expect(alreadyFormatted, '₺35.000,00 tutarındaki 2. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.');

      final smallAmount = formatCapitalInstallmentAccrualToast(
        {'message': '500,00 tutarındaki 1. taksit tahakkuk ettirildi.'},
        installmentNumber: 1,
        budget: Decimal.parse('500.00'),
      );
      expect(smallAmount, '₺500,00 tutarındaki 1. taksit tahakkuk ettirildi.');
    });

    test('formatCapitalInstallmentAccrualToast handles missing message', () {
      final msg = formatCapitalInstallmentAccrualToast(
        {},
        installmentNumber: 3,
        budget: Decimal.parse('12500.50'),
      );
      expect(msg, contains('₺12.500,50'));
      expect(msg, contains('3. taksit'));
    });

    testWidgets('accrual lists the applied advances on a phone', (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => confirmCapitalInstallmentAccrual(
            context,
            isMounted: () => true,
            projectId: 'project',
            installmentNumber: 1,
            budget: Decimal.parse('1000.00'),
            accrueCapitalInstallment: (_, __) async => {
              'success': true,
              'message': 'Tahakkuk edildi.',
              'advance_offsets': [
                {'unit_label': 'A Blok D:6', 'debtor_type': 'OWNER', 'amount': '250.50'},
              ],
            },
          ),
          child: const Text('Accrue'),
        ),
      ))));
      await tester.tap(find.text('Accrue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tahakkuk Ettir'));
      await tester.pumpAndSettle();
      expect(find.text('Otomatik mahsup edilen avanslar'), findsOneWidget);
      expect(find.textContaining('A Blok D:6'), findsOneWidget);
      expect(find.textContaining('₺250,50'), findsOneWidget);
    });

    testWidgets('confirmCapitalInstallmentAccrual clears stale snackbar before opening dialog', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Stale contractor error')),
                  );
                  confirmCapitalInstallmentAccrual(
                    context,
                    isMounted: () => true,
                    accrueCapitalInstallment: (_, __) async => {
                      'success': true,
                      'message': '₺35000.00 tutarındaki 2. taksit tahakkuk ettirildi.',
                    },
                    projectId: 'p1',
                    installmentNumber: 2,
                    budget: Decimal.parse('35000.00'),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Stale contractor error'), findsNothing);
      expect(find.text('Taksit Tahakkuk Onayı'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirm_accrual_dialog')));
      await tester.pumpAndSettle();

      expect(find.textContaining('₺35.000,00'), findsOneWidget);
      expect(find.textContaining('35000.00'), findsNothing);
    });

    testWidgets('RecordDisbursementModal submits cleanly with null activeProject', (tester) async {
      Decimal? submittedAmount;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecordDisbursementModal(
              activeProject: null,
              projectId: 'p1',
              recordCapitalDisbursement: (
                projectId, {
                required String milestoneName,
                String? invoiceNumber,
                required Decimal amount,
                DateTime? disbursementDate,
                required String recipientName,
                required String recipientIban,
                String? paymentReference,
                String? disbursementMethod,
                String? notes,
              }) async {
                submittedAmount = amount;
                return CapitalContractorDisbursementItem(
                  id: 'd1',
                  projectId: projectId,
                  milestoneName: milestoneName,
                  amount: amount,
                  disbursementDate: DateTime(2026, 9, 1),
                  recipientName: recipientName,
                  recipientIban: recipientIban,
                  disbursementMethod: 'BANK_TRANSFER',
                  createdAt: DateTime(2026, 9, 1),
                );
              },
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('input_disbursement_milestone')),
        '1. Hakediş',
      );
      await tester.enterText(
        find.byKey(const Key('input_disbursement_amount')),
        '5000',
      );
      await tester.enterText(
        find.byKey(const Key('input_disbursement_recipient')),
        'Test Müteahhit',
      );
      await tester.enterText(
        find.byKey(const Key('input_disbursement_iban')),
        'TR330006100519786457841326',
      );
      await tester.tap(find.byKey(const Key('btn_submit_disbursement')));
      await tester.pumpAndSettle();

      expect(submittedAmount, Decimal.parse('5000'));
    });

    testWidgets('Kat Malikleri shows previous owner share and collect action', (tester) async {
      UnitCapitalShareItem? collected;
      final project = CapitalProjectItem(
        id: 'p1',
        siteId: 's1',
        title: 'Asansör Yenileme',
        category: 'ELEVATOR',
        totalBudget: Decimal.parse('120000'),
        allocationBasis: 'BY_LAND_SHARE',
        targetStartDate: DateTime(2026, 9, 1),
        status: 'ACTIVE',
        collectedAmount: Decimal.zero,
        disbursedAmount: Decimal.zero,
        remainingFundBalance: Decimal.zero,
        totalUnitsCount: 8,
        installmentsCount: 4,
        createdAt: DateTime(2026, 8, 1),
      );
      final share = UnitCapitalShareItem(
        unitId: 'u1',
        currentOwnerDueIds: const ['current-due'],
        block: 'A',
        unitNumber: 1,
        ownerName: 'Yeni Malik',
        previousOwnerName: 'Eski Malik',
        previousOwnerShare: Decimal.parse('5000.00'),
        previousOwnerPaid: Decimal.parse('5000.00'),
        landShare: 125,
        totalProjectShare: Decimal.parse('15000.00'),
        totalAccrued: Decimal.parse('10000.00'),
        totalPaid: Decimal.parse('5000.00'),
        remainingDebt: Decimal.parse('10000.00'),
        isSettled: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CapitalProjectsSubTabContent(
                activeSubTab: 1,
                project: project,
                installments: const [],
                shares: [share],
                disbursements: const [],
                onAccrueInstallment: (_, __, ___) async {},
                onRecordDisbursement: (_) {},
                onCollectShare: (item) => collected = item,
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('Mevcut malik: ₺10.000,00'), findsOneWidget);
      expect(find.textContaining('Eski malik (Eski Malik): ₺5.000,00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_collect_unit_share_u1')));
      expect(collected?.unitId, 'u1');
    });

    testWidgets('Kat Malikleri clamps current owner share to zero and hides collect when fully previous owner', (tester) async {
      final project = CapitalProjectItem(
        id: 'p1',
        siteId: 's1',
        title: 'Çatı Tamiri',
        category: 'ROOF_FACADE',
        totalBudget: Decimal.parse('900'),
        allocationBasis: 'EQUAL_PER_UNIT',
        targetStartDate: DateTime(2026, 9, 1),
        status: 'ACTIVE',
        collectedAmount: Decimal.zero,
        disbursedAmount: Decimal.zero,
        remainingFundBalance: Decimal.zero,
        totalUnitsCount: 3,
        installmentsCount: 1,
        createdAt: DateTime(2026, 8, 1),
      );
      final share = UnitCapitalShareItem(
        unitId: 'u2',
        block: 'A',
        unitNumber: 2,
        ownerName: 'Yeni Malik',
        previousOwnerName: null,
        previousOwnerShare: Decimal.parse('300.00'),
        previousOwnerPaid: Decimal.zero,
        landShare: 100,
        totalProjectShare: Decimal.parse('300.00'),
        totalAccrued: Decimal.parse('300.00'),
        totalPaid: Decimal.zero,
        remainingDebt: Decimal.parse('300.00'),
        currentOwnerRemainingDebt: Decimal.zero,
        isSettled: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CapitalProjectsSubTabContent(
                activeSubTab: 1,
                project: project,
                installments: const [],
                shares: [share],
                disbursements: const [],
                onAccrueInstallment: (_, __, ___) async {},
                onRecordDisbursement: (_) {},
                onCollectShare: (_) {},
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('Mevcut malik: ₺0,00'), findsOneWidget);
      expect(find.textContaining('Önceki Malikler: ₺300,00'), findsOneWidget);
      expect(find.byKey(const Key('btn_collect_unit_share_u2')), findsNothing);
    });

    test('UnitCapitalShareItem.fromJson computes currentOwnerRemainingDebt for partial transfer', () {
      final partial = UnitCapitalShareItem.fromJson({
        'unit_id': 'u3',
        'block': 'A',
        'unit_number': 3,
        'owner_name': 'Yeni Malik',
        'previous_owner_name': 'Eski Malik',
        'previous_owner_share': '5000.00',
        'previous_owner_paid': '1000.00',
        'land_share': 100,
        'total_project_share': '15000.00',
        'total_accrued': '15000.00',
        'total_paid': '1000.00',
        'remaining_debt': '14000.00',
        'is_settled': false,
      });
      expect(partial.currentOwnerRemainingDebt, Decimal.parse('10000.00'));
    });

    testWidgets('CapitalProjectWizardPage shows first due date and live Decimal split preview', (tester) async {
      List<Map<String, dynamic>>? submittedInstallments;
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: CapitalProjectWizardPage(
            unitCount: 10,
            createCapitalProject: ({
              String? siteId,
              required String title,
              String? category,
              String? description,
              required Decimal totalBudget,
              String? allocationBasis,
              DateTime? targetStartDate,
              DateTime? targetCompletionDate,
              String? contractorName,
              String? contractorTaxNo,
              String? contractorIban,
              Decimal? contractAmount,
              List<Map<String, dynamic>>? installments,
            }) async {
              submittedInstallments = installments;
              return CapitalProjectItem(
                id: 'p2',
                siteId: 's1',
                title: title,
                category: category ?? 'ELEVATOR',
                totalBudget: totalBudget,
                allocationBasis: allocationBasis ?? 'BY_LAND_SHARE',
                targetStartDate: targetStartDate ?? DateTime(2026, 9, 1),
                status: 'ACTIVE',
                collectedAmount: Decimal.zero,
                disbursedAmount: Decimal.zero,
                remainingFundBalance: Decimal.zero,
                totalUnitsCount: 10,
                installmentsCount: installments?.length ?? 4,
                createdAt: DateTime(2026, 8, 1),
              );
            },
          ),
        ),
      );

      expect(find.byKey(const Key('btn_pick_first_due_date')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('input_capital_project_title')),
        'Çatı Yalıtımı',
      );
      await tester.enterText(
        find.byKey(const Key('input_capital_project_budget')),
        '120000',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('capital_project_split_preview')), findsOneWidget);
      expect(find.textContaining('₺30.000,00'), findsOneWidget);
      expect(find.textContaining('₺12.000,00 toplam'), findsOneWidget);
      expect(find.textContaining('₺3.000,00 / taksit'), findsOneWidget);

      final category = find.byKey(
        const Key('dropdown_capital_project_category'),
      );
      await tester.ensureVisible(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Çatı & Dış Cephe Yalıtımı').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('btn_submit_capital_project')));
      await tester.tap(find.byKey(const Key('btn_submit_capital_project')));
      await tester.pumpAndSettle();
      expect(submittedInstallments?.length, 4);
    });
  });

  group('#1798 web reload notice and return target', () {
    test('safeReturnTarget allows relative resident routes and rejects external/auth routes', () {
      expect(
        AppRouterDelegate.safeReturnTarget(Uri.parse('/resident/home')),
        Uri.parse('/resident/home'),
      );
      expect(
        AppRouterDelegate.safeReturnTarget(Uri.parse('/resident/statement')),
        Uri.parse('/resident/statement'),
      );
      expect(
        AppRouterDelegate.safeReturnTarget(Uri.parse('https://evil.example/x')),
        isNull,
      );
      expect(
        AppRouterDelegate.safeReturnTarget(Uri.parse('//evil.example/x')),
        isNull,
      );
      expect(AppRouterDelegate.safeReturnTarget(Uri.parse('/login')), isNull);
    });

    test('preserves resident return target across /login redirect when sessionNotice is set', () async {
      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
      );
      controller.loadTestFixtures();
      controller.authSessionStore.sessionNotice = AppStrings.sessionEndedNotice;

      final router = AppRouterDelegate(
        controller,
        initialBrowserUriProvider: () =>
            Uri.parse('https://sitepulse.test/#/resident/unit'),
      );
      addTearDown(router.dispose);

      // Browser starts at root fallback while fragment holds /resident/unit.
      await router.setNewRoutePath(Uri.parse('/'));
      expect(router.currentConfiguration.path, '/login');
      expect(
        controller.authSessionStore.sessionNotice,
        AppStrings.sessionEndedNotice,
      );

      // Subsequent /login redirect must NOT drop the remembered target while notice is active.
      await router.setNewRoutePath(Uri.parse('/login'));

      // Signing back in as homeOwner returns directly to /resident/unit.
      controller.authSessionStore.isAuthenticated = true;
      controller.switchSessionRole(UserRole.homeOwner);
      expect(router.currentConfiguration.path, '/resident/unit');
    });
  });
}
