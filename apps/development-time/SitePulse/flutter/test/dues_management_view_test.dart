@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_flats_section.dart';
import 'package:sitepulse/ui/components/dues/flat_reminders.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

void main() {
  for (final size in [const Size(1280, 800), const Size(375, 812)]) {
    // covers: SC-11-15-16
    testWidgets('flat collection offers all periods for the selected debtor at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      controller.residentsController.homeOwners = [
        HomeOwnerItem.fromJson({'unit_id': 'u-1989', 'block': 'A', 'unit_no': 5}),
      ];
      final flat = FlatPaymentStatus(
        id: 'u-1989', block: 'A Blok', unitNo: 5,
        residentName: 'Current Owner', amountDue: Decimal.zero,
        olderDebt: Decimal.parse('3797.50'), daysOverdue: 0, isPaid: true,
        openDebtsByRole: {'OWNER': Decimal.parse('3797.50')},
        openDebtorNames: const ['Former Owner'],
        openDebtors: [
          OpenFlatDebtor(debtorType: 'OWNER', personId: 9001, name: 'Former Owner',
            amount: Decimal.parse('3797.50'), dueIds: const ['old-1', 'old-2']),
        ],
      );
      controller.setFlatsForTesting([flat]);
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
        Scaffold(body: TextButton(
          onPressed: () => openFlatCollection(context, controller, flat, () {}),
          child: const Text('Collect'),
        )),
      )));
      await tester.tap(find.text('Collect'));
      await tester.pumpAndSettle();
      expect(find.text('3.797,50'), findsWidgets);
      expect(find.text('Former Owner'), findsWidgets);
      expect(flat.hasOpenDebt, isTrue);
      expect(flat.debtorLabel, 'Former Owner');
      expect(listedFlatAmount(flat), Decimal.parse('3797.50'));
      controller.dispose();
    });
  }
  _tariffSummaryTest();
  group('Dues Management Dedicated Tab & Unmatched Bank Pool Tests', () {
    late DashboardController controller;

    setUp(() {
      controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
    });

    // covers: SC-11-15-19
    testWidgets('phone shows the first dues action without scrolling', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('Yönetici')),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = [...controller.currentMonthFlats]
        ..sort((a, b) {
          final debt = (a.isDebtFree ? 1 : 0).compareTo(b.isDebtFree ? 1 : 0);
          if (debt != 0) return debt;
          final overdue = b.daysOverdue.compareTo(a.daysOverdue);
          if (overdue != 0) return overdue;
          final block = a.block.compareTo(b.block);
          return block != 0 ? block : a.unitNo.compareTo(b.unitNo);
        });
      final action = find.byKey(Key('dues_collect_${first.first.id}'));
      expect(action, findsOneWidget);
      expect(tester.getBottomRight(action).dy, lessThan(812));
      expect(find.text('Tahakkuk'), findsOneWidget);
      await tester.tap(find.byTooltip('İşlemler'));
      await tester.pumpAndSettle();
      expect(find.text('Excel / Ekstre Yükle'), findsOneWidget);
      await tester.tap(find.byTooltip('İşlemleri kapat'));
      await tester.pumpAndSettle();
      expect(find.text('Excel / Ekstre Yükle'), findsNothing);
      await tester.tap(find.byKey(const Key('btn_open_accrual_dialog')));
      await tester.pumpAndSettle();
      expect(find.text('Tahakkuk Ettir'), findsOneWidget);
    });

    test('when switching dues month then recalculates and displays monthly paid and overdue counts', () {
      expect(controller.selectedDuesMonth, 'Eylül 2026');
      final sepSummary = controller.currentMonthSummary;
      expect(sepSummary.totalUnitsCount, 12);
      expect(sepSummary.paidUnitsCount, 3);
      expect(sepSummary.unpaidUnitsCount, 9);
      expect(sepSummary.overdueUnitsCount, 3);

      // Switch to Ağustos 2026
      controller.setSelectedDuesMonth('Ağustos 2026');
      expect(controller.selectedDuesMonth, 'Ağustos 2026');
      final augSummary = controller.currentMonthSummary;
      expect(augSummary.paidUnitsCount, 10);
      expect(augSummary.overdueUnitsCount, 2);

      // Switch to Temmuz 2026
      controller.setSelectedDuesMonth('Temmuz 2026');
      final julSummary = controller.currentMonthSummary;
      expect(julSummary.paidUnitsCount, 11);
      expect(julSummary.overdueUnitsCount, 1);
    });

    testWidgets('a fully billed month says how the next one is billed', (
      tester,
    ) async {
      controller.setDuesPeriodsForTesting([
        DuesPeriodItem(
          id: '1',
          siteId: '1',
          periodName: 'Eylül 2026',
          dueDate: DateTime(2026, 9, 15),
          totalUnitsCount: 2,
          accruedUnitsCount: 2,
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesManagementView(controller: controller),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('accrual_complete_hint')), findsOneWidget);
    });

    test(
      'reconciliation queue identifies unmatched bank transactions in pool',
      () {
        expect(controller.unmatchedBankCount, 2);
        final unmatched = controller.unmatchedBankTransactions;
        expect(unmatched.length, 2);
        expect(unmatched.first.status, 'ESLESTIRILEMEDI');
        expect(unmatched.first.confidenceScore, 0);

        // Manually match one of them
        controller.manuallyAssignFlatToTransaction(
          matchId: unmatched.first.matchId,
          block: 'A',
          unitNo: 14,
        );

        // Unmatched count drops by 1
        expect(controller.unmatchedBankCount, 1);
      },
    );

    testWidgets(
      'DashboardScreen renders Aidat Yönetimi bottom tab for Site Manager and switches view',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: DashboardScreen(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        // Verify bottom navigation bar has Aidat Yönetimi tab
        final duesTabFinder = find.text('Aidat Yönetimi');
        expect(duesTabFinder, findsOneWidget);

        // Tap on Aidat Yönetimi tab
        await tester.ensureVisible(duesTabFinder);
        await tester.pumpAndSettle();
        await tester.tap(duesTabFinder);
        await tester.pumpAndSettle();

        // Verify DuesManagementView is displayed with month selector and metrics
        expect(find.text('Eylül 2026'), findsWidgets);
        expect(find.text('Excel / Ekstre Yükle'), findsOneWidget);
        expect(find.text('Eylül 2026 Tahsilat Performansı'), findsOneWidget);
        expect(find.text('Bu Dönemi Ödeyen'), findsOneWidget);
        expect(find.text('Bu Dönemi Ödemeyen'), findsOneWidget);

        // Verify dual section segment control
        expect(find.text('Daire Aidat Durumları'), findsOneWidget);
        expect(find.textContaining('Eşleşmeyenler'), findsOneWidget);

        // Verify alert banner for unmatched bank transfers is visible
        expect(
          find.textContaining('Banka hesabında henüz daireyle eşleşmemiş'),
          findsOneWidget,
        );

        // Tap on Unmatched Bank Pool segment
        await tester.ensureVisible(find.textContaining('Eşleşmeyenler'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Eşleşmeyenler'));
        await tester.pumpAndSettle();

        // Verify unmatched cards and Daire Seç & Eşle button
        expect(find.text('Daire Belirlenemedi'), findsWidgets);
        expect(find.text('Daire Seç & Eşle'), findsWidgets);
      },
    );

    // covers: SC-02-02-12
    testWidgets(
      'on a phone the selected tab list sits above the month summaries',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(375, 812));
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1;
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        double top(Finder finder) => tester.getTopLeft(finder.first).dy;
        final summaries = find.text('Eylül 2026 Tahsilat Performansı');

        expect(top(find.textContaining('Geciken (')), lessThan(top(summaries)));

        await tester.ensureVisible(find.byKey(const Key('segment_tab_3')));
        await tester.tap(find.byKey(const Key('segment_tab_3')));
        await tester.pumpAndSettle();
        final queue = find.text('Daire Belirlenemedi');
        expect(top(queue), lessThan(top(summaries)));
        expect(top(queue), lessThan(top(find.byTooltip('Önceki ay'))));
      },
    );

    // covers: SC-02-02-15
    testWidgets(
      'on desktop the month summaries appear only on the flats tab',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final summaryTitle = find.text('Eylül 2026 Tahsilat Performansı');
        expect(summaryTitle, findsOneWidget);

        await tester.tap(find.byKey(const Key('segment_tab_2')));
        await tester.pumpAndSettle();
        expect(summaryTitle, findsNothing);

        await tester.tap(find.byKey(const Key('segment_tab_0')));
        await tester.pumpAndSettle();
        expect(summaryTitle, findsOneWidget);
      },
    );

    // covers: SC-02-02-02
    testWidgets(
      'overdue badge shows the exact days overdue in the danger colour',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        controller.setFlatFilter('OVERDUE');
        await tester.pumpAndSettle();

        // The fixtures make A Blok D:14 ten days and A Blok D:15 five days overdue.
        final tenDays = find.text('10 Gün Gecikti');
        expect(tenDays, findsOneWidget);
        expect(
          tester.widget<Text>(tenDays).style?.color,
          AppColors.dangerText(tester.element(tenDays)),
        );
        expect(find.text('5 Gün Gecikti'), findsOneWidget);
      },
    );

    testWidgets(
      'DuesManagementView opens intermediate import summary dialog when importing bank file',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap on Excel / Ekstre Yükle button
        await tester.ensureVisible(find.text('Excel / Ekstre Yükle'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Excel / Ekstre Yükle'));
        await tester.pumpAndSettle();

        // Verify import options sheet appears
        expect(find.text('Banka Ekstresi / Excel İçe Aktar'), findsOneWidget);
        expect(
          find.text('Cihazdan Dosya Seç (.xlsx)'),
          findsOneWidget,
        );
      },
    );

    // covers: SC-07-07-03
    testWidgets(
      'DuesManagementView opens Toplu Aidat Tahakkuku confirmation dialog with duplicate prevention note',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap on Toplu Aidat Tahakkuku button
        final accrueBtn = find.text('Toplu Aidat Tahakkuku');
        expect(accrueBtn, findsOneWidget);
        await tester.ensureVisible(accrueBtn);
        await tester.pumpAndSettle();
        await tester.tap(accrueBtn);
        await tester.pumpAndSettle();

        // Verify dialog is shown
        // Full-screen page title (the calling screen is now covered, so its button is offstage)
        expect(find.text('Toplu Aidat Tahakkuku'), findsOneWidget);
        expect(find.text('Tahakkuk Dönemi:'), findsOneWidget);
        // The dialog shows unit tariffs from site data, not a fixed amount.
        expect(
          find.text(
            accrualTariffSummary(
              controller.homeOwners,
              controller.houseTypes,
              findDuesPeriod(
                controller.duesPeriods,
                controller.selectedDuesMonth,
              ),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Mükerrer tahakkuklar sistem tarafından engellenir',
          ),
          findsOneWidget,
        );
        expect(find.text('Tahakkuk Ettir'), findsOneWidget);

        // Confirm accrual
        await tester.ensureVisible(find.text('Tahakkuk Ettir'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tahakkuk Ettir'));
        await tester.pumpAndSettle();

        // Verify snackbar feedback is displayed
        expect(find.byType(SnackBar), findsOneWidget);
      },
    );

    // covers: SC-02-02-03, SC-02-02-04
    testWidgets(
      'DuesFlatsSection renders wide table with header labels and Ödeme Bekliyor for 0-day unpaid',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final searchController = TextEditingController();
        addTearDown(searchController.dispose);

        final flats = [
          FlatPaymentStatus(
            id: 'u-overdue',
            block: 'A Blok',
            unitNo: 10,
            residentName: 'Overdue Resident',
            amountDue: Decimal.fromInt(1800),
            isPaid: false,
            daysOverdue: 9,
          ),
          FlatPaymentStatus(
            id: 'u-pending',
            block: 'A Blok',
            unitNo: 1,
            residentName: 'Ali Veli',
            amountDue: Decimal.fromInt(1800),
            isPaid: false,
            daysOverdue: 0,
          ),
          FlatPaymentStatus(
            id: 'u-paid',
            block: 'A Blok',
            unitNo: 2,
            residentName: 'Ayşe Yılmaz',
            amountDue: Decimal.fromInt(1800),
            isPaid: true,
            daysOverdue: 0,
            paidDateStr: '01.12',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesFlatsSection(
                  controller: controller,
                  flats: flats,
                  searchController: searchController,
                  query: '',
                  onQueryChanged: (_) {},
                  onChanged: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Daire Aidat Durumları · Eylül 2026 dönemi'),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(find.text('Overdue Resident')).dy,
          lessThan(tester.getTopLeft(find.text('Ali Veli')).dy),
        );
        expect(
          tester.getTopLeft(find.text('Ali Veli')).dy,
          lessThan(tester.getTopLeft(find.text('Ayşe Yılmaz')).dy),
        );

        // Wide table headers
        expect(find.text('DAİRE'), findsOneWidget);
        expect(find.text('BORÇLU'), findsOneWidget);
        expect(find.text('SAKİN'), findsNothing);
        expect(find.text('DURUM'), findsOneWidget);
        expect(find.text('TUTAR'), findsOneWidget);
        expect(find.text('İŞLEMLER'), findsOneWidget);

        // Compact icon button on desktop for resident module
        expect(
          find.descendant(
            of: find.byKey(const Key('dues_flat_resident_module_u-pending')),
            matching: find.byIcon(Icons.person_search),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('dues_collect_u-pending')), findsOneWidget);
        expect(find.byKey(const Key('dues_collect_u-paid')), findsNothing);

        // 0 days overdue unpaid flat shows Ödeme Bekliyor in warning colour
        final pendingText = find.text('Ödeme Bekliyor');
        expect(pendingText, findsOneWidget);
        expect(
          tester.widget<Text>(pendingText).style?.color,
          AppColors.warningText(tester.element(pendingText)),
        );
      },
    );

    // covers: SC-02-02-05, SC-02-02-06
    testWidgets(
      'DuesFlatsSection shows older arrears and the no-resident empty state',
      (tester) async {
        final searchController = TextEditingController();
        addTearDown(searchController.dispose);

        for (final width in [1024.0, 400.0]) {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: DuesFlatsSection(
                    controller: controller,
                    flats: [
                      FlatPaymentStatus(
                        id: 'u-arrears',
                        block: 'A Blok',
                        unitNo: 2,
                        residentName: 'Ali Veli',
                        amountDue: Decimal.fromInt(1500),
                        olderDebt: Decimal.fromInt(1850),
                        isPaid: false,
                        daysOverdue: 9,
                      ),
                      FlatPaymentStatus(
                        id: 'u-vacant',
                        block: 'A Blok',
                        unitNo: 7,
                        residentName: '',
                        amountDue: Decimal.fromInt(1500),
                        isPaid: false,
                        daysOverdue: 9,
                      ),
                    ],
                    searchController: searchController,
                    query: '',
                    onQueryChanged: (_) {},
                    onChanged: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('${formatTry(Decimal.fromInt(1850))} eski borç dahil'),
            findsOneWidget,
          );
          // covers: SC-02-02-13
          expect(find.textContaining('eski borç dahil'), findsOneWidget);
          expect(
            find.byKey(const Key('dues_older_debt_u-vacant')),
            findsNothing,
          );
          expect(find.text('Kayıtlı sakin yok'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        await tester.tap(find.byKey(const Key('dues_older_debt_u-arrears')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ResidentStatementPage>(find.byType(ResidentStatementPage))
              .unitId,
          'u-arrears',
        );
      },
    );

    testWidgets(
      'DuesFlatsSection renders narrow mobile cards at 400px without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final searchController = TextEditingController();
        addTearDown(searchController.dispose);

        final flats = [
          FlatPaymentStatus(
            id: 'u-mobile-1',
            block: 'B Blok',
            unitNo: 5,
            residentName: 'Mehmet Demir',
            amountDue: Decimal.fromInt(1800),
            isPaid: false,
            daysOverdue: 0,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesFlatsSection(
                  controller: controller,
                  flats: flats,
                  searchController: searchController,
                  query: '',
                  onQueryChanged: (_) {},
                  onChanged: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mobile card layout: no desktop table headers
        expect(find.text('DAİRE'), findsNothing);
        expect(find.text('B Blok D:5'), findsOneWidget);
        expect(find.text('Ödeme Bekliyor'), findsOneWidget);
        expect(find.text('Tahsilat Gir'), findsOneWidget);
        expect(
          find.byKey(const Key('dues_collect_u-mobile-1')),
          findsOneWidget,
        );
        expect(find.text('Sakin Modülü'), findsOneWidget);
        expect(
          find.byKey(const Key('dues_flat_resident_module_u-mobile-1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'aging refreshes with fresh data right after monthly dues accrual',
      (tester) async {
        final previous = ApiClient.transport;
        addTearDown(() => ApiClient.transport = previous);
        var accrued = false;
        var agingRequests = 0;
        var collectionsRequests = 0;
        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/dues/accrue-period') {
            accrued = true;
            return http.Response(
              jsonEncode({
                'period': 'Kasım 2026',
                'message': 'Tahakkuk tamamlandı.',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/payments/debt-aging') {
            agingRequests++;
            final total = accrued ? '6252.50' : '525.88';
            return http.Response(
              jsonEncode({
                'as_of_date': '2026-11-19T00:00:00Z',
                'total_current': total,
                'total_1_30_days': '0',
                'total_31_60_days': '0',
                'total_60_plus_days': '0',
                'total_penalty': '0',
                'grand_total': total,
                'brackets': <Object>[],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/collections/workspace') {
            collectionsRequests++;
            return http.Response(
              jsonEncode({
                'summary': {
                  'total_open': accrued ? '6252.50' : '525.88',
                  'debtor_count': 0,
                },
                'rows': <Object>[],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/reconciliation-queue') ||
              request.url.path.endsWith('/dues/periods')) {
            return http.Response(
              '[]',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final liveController = DashboardController(startAuthenticated: true)
          ..loadTestFixtures()
          ..switchSessionRole(UserRole.siteManager);
        addTearDown(liveController.dispose);
        liveController.isTestMode = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DuesManagementView(
                  controller: liveController,
                  initialSegment: 2,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('₺525,88'), findsWidgets);
        final agingBeforeAccrual = agingRequests;
        final collectionsBeforeAccrual = collectionsRequests;

        await liveController.accrueMonthlyDues(
          period: 'Kasım 2026',
          siteId: '1',
        );
        await tester.pumpAndSettle();

        expect(find.text('₺6.252,50'), findsWidgets);
        expect(find.text('₺525,88'), findsNothing);
        expect(agingRequests, agingBeforeAccrual + 1);
        expect(collectionsRequests, collectionsBeforeAccrual + 1);
      },
    );
  });
}

void _tariffSummaryTest() {
  test('tariff summary groups units by house type tariff', () {
    final units = [
      for (final no in [1, 2])
        HomeOwnerItem(
          unitId: 'u$no',
          siteId: 's1',
          block: 'A',
          unitNo: no,
          floor: 1,
          ownerFullName: 'Malik $no',
          email: '',
          phone: '',
          landShare: '10',
          monthlyDues: Decimal.parse('1400.00'),
          houseType: 'Flat',
          isResident: false,
          mustChangePassword: false,
          createdAt: DateTime(2026),
        ),
    ];
    final summary = accrualTariffSummary(units, [
      HouseTypeTariff(
        id: 't1',
        siteId: 's1',
        typeName: 'Flat',
        duesAmount: Decimal.parse('1500.00'),
      ),
    ], null);
    expect(summary, contains('Flat: ₺1.400,00 × 2 daire'));
    expect(summary, contains('Tahmini toplam: ₺2.800,00'));
    expect(summary, contains('2 dairede tipe göre özel aidat tutarı tanımlı.'));
  });

  test('tariff summary reports untariffed flats as skipped without estimating 1400', () {
    final untariffed = [
      for (final no in [1, 2, 3])
        HomeOwnerItem(
          unitId: 'u$no',
          siteId: 's1',
          block: 'A',
          unitNo: no,
          floor: 1,
          ownerFullName: 'Malik $no',
          email: '',
          phone: '',
          landShare: '10',
          monthlyDues: Decimal.zero,
          houseType: null,
          isResident: true,
          mustChangePassword: false,
          createdAt: DateTime(2026),
        ),
    ];

    final summary = accrualTariffSummary(untariffed, const [], null);
    expect(summary, contains('3 dairede tarife tanımlı değil; tahakkukta atlanacak.'));
    expect(summary, isNot(contains('1.400')));
    expect(summary, isNot(contains('Tahmini toplam')));

    final mixed = [
      ...untariffed,
      HomeOwnerItem(
        unitId: 'u4',
        siteId: 's1',
        block: 'A',
        unitNo: 4,
        floor: 1,
        ownerFullName: 'Malik 4',
        email: '',
        phone: '',
        landShare: '10',
        monthlyDues: Decimal.parse('1500.00'),
        houseType: '2+1',
        isResident: true,
        mustChangePassword: false,
        createdAt: DateTime(2026),
      ),
    ];
    final mixedSummary = accrualTariffSummary(mixed, [
      HouseTypeTariff(
        id: 't1',
        siteId: 's1',
        typeName: '2+1',
        duesAmount: Decimal.parse('1500.00'),
      ),
    ], null);
    expect(mixedSummary, contains('2+1: ₺1.500,00 × 1 daire'));
    expect(mixedSummary, contains('Tahmini toplam: ₺1.500,00'));
    expect(mixedSummary, contains('3 dairede tarife tanımlı değil; tahakkukta atlanacak.'));
  });
}
