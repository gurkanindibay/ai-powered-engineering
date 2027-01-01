@Tags(['finance'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

import 'test_fixtures.dart';
import 'support/site_occupancy_response.dart';

void main() {
  group('Payment Tracking & Debt Aging Module Tests', () {
    late DashboardController controller;

    setUp(() {
      controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
    });

    test('manual payment exposes localized permission refusal', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() => ApiClient.transport = originalTransport);
      ApiClient.transport = MockClient((request) async => http.Response(
        jsonEncode({'error': {'code': 'PERMISSION_DENIED'}}), 403,
        headers: {'content-type': 'application/json'},
      ));
      final networkController = DashboardController(isTestMode: false);
      addTearDown(networkController.dispose);
      final receipt = await networkController.recordManualPayment(
        unitId: '2', amount: Decimal.parse('100'), payerName: 'Resident',
        payerRole: 'OWNER', paymentChannel: 'MANUAL_CASH', siteId: '1',
      );
      expect(receipt, isNull);
      expect(networkController.paymentsController.manualPaymentError,
          'Bu işlem için yetkiniz bulunmuyor.');
    });

    test('payment entry parses allocated periods and defaults missing periods', () {
      final entry = PaymentEntryDto.fromJson({'settled_periods': ['Eylül 2026', 'Ekim 2026']});
      expect(entry.settledPeriods, ['Eylül 2026', 'Ekim 2026']);
      expect(PaymentEntryDto.fromJson({}).settledPeriods, isEmpty);
    });

    testWidgets('payment cards show allocated months from the receipt', (tester) async {
      final originalTransport = ApiClient.transport;
      addTearDown(() => ApiClient.transport = originalTransport);
      ApiClient.transport = MockClient((request) async => http.Response(
        jsonEncode({
          'entries': [{
            'id': 42, 'site_id': '1', 'unit_id': '2', 'payer_name': 'Resident',
            'amount': '100.00', 'payment_date': '2026-11-19T12:00:00Z',
            'settled_periods': ['Eylül 2026', 'Ekim 2026'],
          }],
          'total_volume': '100.00', 'settled_volume': '100.00',
          'unmatched_volume': '0.00', 'total_count': 1,
        }), 200, headers: {'content-type': 'application/json'},
      ));
      final networkController = DashboardController(isTestMode: false);
      addTearDown(networkController.dispose);
      await networkController.fetchPaymentStream(siteId: '1');
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: PaymentStreamWidget(controller: networkController, autoLoad: false, isEmbedded: true),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Dönem: Eylül 2026'), findsOneWidget);
      expect(find.text('Dönem: Ekim 2026'), findsOneWidget);
    });

    test('when fetching payment stream in test mode then returns mock stream entries and KPIs', () async {
      await controller.fetchPaymentStream();
      expect(controller.paymentStream, isNotNull);
      final stream = controller.paymentStream!;
      expect(stream.entries.isNotEmpty, isTrue);
      expect(stream.totalCount, stream.entries.length);
      expect(stream.totalVolume.toDouble(), greaterThan(0));

      final first = stream.entries.first;
      expect(first.receiptNumber, contains('TAH-'));
      expect(first.payerName.isNotEmpty, isTrue);
      expect(first.amount.toDouble(), greaterThan(0));
    });

    test(
      'payment stream query includes selected filters and search term',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() => ApiClient.transport = originalTransport);
        final requests = <http.Request>[];
        ApiClient.transport = MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/payments/stream') {
            return http.Response(
              jsonEncode({
                'entries': <Object?>[],
                'total_volume': '0.00',
                'settled_volume': '0.00',
                'unmatched_volume': '0.00',
                'total_count': 0,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200);
        });

        final networkController = DashboardController(isTestMode: false);
        addTearDown(networkController.dispose);
        await networkController.fetchPaymentStream(
          siteId: 'site-1',
          channel: 'MANUAL_CASH',
          payerRole: 'TENANT',
          settlementStatus: 'UNMATCHED',
          search: 'TAH-2026-000099',
        );

        final streamRequests = requests
            .where((request) => request.url.path == '/api/v1/payments/stream')
            .toList();
        expect(streamRequests, hasLength(1));
        expect(streamRequests.single.url.queryParameters, {
          'site_id': 'site-1',
          'channel': 'MANUAL_CASH',
          'payer_role': 'TENANT',
          'settlement_status': 'UNMATCHED',
          'search': 'TAH-2026-000099',
        });
      },
    );

    // covers: SC-09-01-02
    test('when fetching debt aging report then returns brackets with 0-30, 31-60, and 60+ days', () async {
      await controller.fetchDebtAgingReport();
      expect(controller.debtAgingReport, isNotNull);
      final report = controller.debtAgingReport!;
      expect(report.brackets.isNotEmpty, isTrue);
      expect(report.grandTotal.toDouble(), greaterThan(0));
      expect(report.totalPenalty.toDouble(), greaterThanOrEqualTo(0));

      final firstBracket = report.brackets.first;
      expect(firstBracket.unitLabel.isNotEmpty, isTrue);
      expect(firstBracket.residentName.isNotEmpty, isTrue);
      expect(firstBracket.totalOutstanding.toDouble(), greaterThan(0));
      final sumOfBuckets =
          firstBracket.currentDue +
          firstBracket.overdue1to30Days +
          firstBracket.overdue31to60Days +
          firstBracket.overdue60PlusDays +
          firstBracket.accruedDelayPenalty;
      expect(firstBracket.totalOutstanding, equals(sumOfBuckets));
    });

    test('when recording manual cash payment then returns receipt and updates stream', () async {
      final res = await controller.recordManualPayment(
        unitId: 'unit-1',
        payerName: 'Gürkan İndibay',
        payerRole: 'TENANT',
        amount: Decimal.parse('1250.00'),
        paymentChannel: 'CASH',
        description: 'Elden nakit Ekim 2026 aidatı (Ref: ELDEN-MAKBUZ-001)',
      );

      expect(res, isNotNull);
      expect(res!.receiptNumber, contains('TAH-'));
      expect(res.allocatedPrincipal, Decimal.parse('1250.00'));
      expect(res.payerName, 'Gürkan İndibay');
    });

    // covers: SC-09-06-02
    test('when executing inter-ledger transfer then returns success and receipt number', () async {
      final res = await controller.executeInterLedgerTransfer(
        unitId: 'unit-2',
        amount: Decimal.parse('500.00'),
        note: 'Fazla ödenen aidat avansı asansör demirbaşına aktarıldı',
      );

      expect(res, isNotNull);
      expect(res!['success'], isTrue);
      expect(res['receipt_number'], contains('TAH-'));
      expect(res['remaining_advance_balance'], '500.00');
    });

    // covers: SC-09-07-01
    test('when transferring property ownership then records new owner and freezes old liabilities', () async {
      final res = await controller.transferUnitOwnership(
        unitId: 'unit-3',
        newOwnerName: 'Ahmet YeniMalik',
        newOwnerPhone: '05559998877',
        newOwnerEmail: 'ahmet@yenimalik.com',
        notes: 'Noter Satış Sözleşmesi No: 12345',
      );

      expect(res, isNotNull);
      expect(res!['success'], isTrue);
      expect(res['new_owner_name'], 'Ahmet YeniMalik');
    });

    testWidgets(
      'PaymentTrackingPage renders stream items, aging tabs, and search bar',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await controller.fetchPaymentStream();
        await controller.fetchDebtAgingReport();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PaymentTrackingPage(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        // Check header title and KPI summary
        expect(find.text('Tahsilat & Ödeme Takibi'), findsOneWidget);
        expect(
          find.textContaining('Çok Kanallı Kasa & Yaşlandırma'),
          findsOneWidget,
        );
        expect(find.text('TOPLAM TAHSİLAT HACMİ'), findsOneWidget);
        expect(find.textContaining('İşlem'), findsWidgets);

        // Check Tabs
        expect(find.text('Tahsilat Akışı (Stream)'), findsOneWidget);
        expect(find.text('Borç Yaşlandırma (Aging)'), findsOneWidget);

        // Check Unified Bank Reconciliation action buttons
        expect(
          find.byKey(const Key('action_open_bank_reconciliation')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('btn_stream_upload_bank_statement')),
          findsOneWidget,
        );

        // Switch to Borç Yaşlandırma Tab
        await tester.ensureVisible(find.text('Borç Yaşlandırma (Aging)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Borç Yaşlandırma (Aging)'));
        await tester.pumpAndSettle();

        expect(find.text('Daire Bazlı Borç Yaşlandırma'), findsOneWidget);
        expect(find.text('Yasal gecikme tazminatı, aylık %5'), findsOneWidget);
        expect(find.text('Vadesi Gelmemiş'), findsOneWidget);
      },
    );

    testWidgets(
      'PaymentTrackingPage renders unmatched bank transactions banner and opens reconciliation',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        controller.setReconciliationQueueForTesting([
          ReconciliationQueueItem(
            matchId: 'recon-unmatched-1',
            transaction: BankStatementParsedItem(
              transactionId: 'TXN-UNMATCHED-1',
              date: DateTime.now(),
              senderName: 'Bilinmeyen Gönderen',
              amount: Decimal.parse('850.00'),
              currency: 'TRY',
              description: 'Açıklamasız Havale',
            ),
            status: 'ESLESTIRILEMEDI',
            confidenceScore: 20,
            amountMatchesBalance: false,
          ),
        ]);

        await controller.fetchPaymentStream();
        await controller.fetchDebtAgingReport();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PaymentTrackingPage(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        // Check warning banner is rendered
        expect(
          find.byKey(const Key('banner_unmatched_bank_transactions')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Banka Ekstresinde Eşleşme Bekleyen 1 İşlem Var'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('btn_resolve_unmatched_bank')),
          findsOneWidget,
        );

        // Tap to open Bank Statement Reconciliation Page
        await tester.tap(find.byKey(const Key('btn_resolve_unmatched_bank')));
        await tester.pumpAndSettle();

        expect(find.byType(BankStatementReconciliationPage), findsOneWidget);
      },
    );

    testWidgets(
      'manual cash collection validates the amount and issues a receipt',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        await controller.fetchPaymentStream();
        await controller.fetchDebtAgingReport();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PaymentTrackingPage(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Manuel Tahsilat Girişi'));
        await tester.pumpAndSettle();
        expect(find.text('Manuel Tahsilat Girişi'), findsOneWidget);
        final role = tester.widget<DropdownButtonFormField<String>>(
          find.byKey(const Key('payment_manual_role')),
        );
        expect(role.decoration.labelText, 'Ödeyen Rolü');
        await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
        await tester.pumpAndSettle();
        expect(find.text('Tutar zorunludur'), findsOneWidget);

        await tester.enterText(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.decoration?.labelText == 'Tahsil Edilen Tutar (₺)',
          ),
          '1600,75',
        );
        await tester.enterText(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.hintText == 'Örn: Kerem Yılmaz',
          ),
          'Kerem Yılmaz',
        );
        await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
        await tester.pumpAndSettle();
        expect(find.text('Dijital Tahsilat Makbuzu'), findsOneWidget);
        expect(find.text('TAH-2026-000099'), findsOneWidget);
      },
    );

    testWidgets(
      'payment stream filters and search can be changed and cleared',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());
        await controller.fetchPaymentStream();
        await controller.fetchDebtAgingReport();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PaymentTrackingPage(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        final channelFilter = find.text('Kanal: Tüm Kanallar');
        await tester.ensureVisible(channelFilter);
        await tester.tap(channelFilter);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('filter_channel_option_MANUAL_CASH')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Kanal: Elden Nakit'), findsOneWidget);

        final roleFilter = find.text('Rol: Tüm Roller');
        await tester.ensureVisible(roleFilter);
        await tester.tap(roleFilter);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('filter_role_option_TENANT')));
        await tester.pumpAndSettle();
        expect(find.text('Rol: Kiracı'), findsOneWidget);

        final settlementFilter = find.text('Durum: Tüm Durumlar');
        await tester.ensureVisible(settlementFilter);
        await tester.tap(settlementFilter);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('filter_settlement_option_UNMATCHED')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Durum: Havuzda Bekleyen'), findsOneWidget);

        final search = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText ==
                  'Sakin adı, daire no, makbuz no veya açıklama ara...',
        );
        await tester.enterText(search, 'TAH-2026-000002');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Aramayı temizle'), findsOneWidget);
        await tester.tap(find.text('Temizle'));
        await tester.pumpAndSettle();
        expect(find.text('Kanal: Tüm Kanallar'), findsOneWidget);
        expect(find.text('Rol: Tüm Roller'), findsOneWidget);
        expect(find.text('Durum: Tüm Durumlar'), findsOneWidget);
        await tester.tap(find.byTooltip('Aramayı temizle'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Aramayı temizle'), findsNothing);
      },
    );

    testWidgets(
      'DuesManagementView contains Tahsilat & Kasa Takibi action button',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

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

        expect(
          find.byKey(const Key('action_payment_tracking')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ManagerCockpitView provides navigation to unified dues and cash management',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        bool navigatedToDues = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ManagerCockpitView(
                  controller: controller,
                  onAddResidentTap: () {},
                  onNavigateToDuesTab: () => navigatedToDues = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final duesNavBtn = find.byKey(
          const Key('btn_open_unified_dues_center'),
        );
        expect(duesNavBtn, findsOneWidget);
        await tester.ensureVisible(duesNavBtn);
        await tester.pumpAndSettle();
        await tester.tap(duesNavBtn);
        await tester.pumpAndSettle();
        expect(navigatedToDues, isTrue);
      },
    );

    // covers: SC-09-01-03
    testWidgets(
      'opening payment tracking from the dues view sends one stream request',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final streamRequests = _countPaymentStreamRequests(controller);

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
        expect(
          streamRequests,
          isEmpty,
          reason: 'the dues view must not load the stream before it is opened',
        );

        await tester.tap(find.byKey(const Key('action_payment_tracking')));
        await tester.pumpAndSettle();
        expect(
          streamRequests,
          hasLength(1),
          reason:
              'the action button and the segment it mounts must not both fetch',
        );

        // Re-selecting the active segment is the refresh gesture: one request,
        // not a second copy from a remount.
        await tester.tap(find.byKey(const Key('action_payment_tracking')));
        await tester.pumpAndSettle();
        expect(streamRequests, hasLength(2));

        // Leaving and re-entering the segment is one user action per entry, and
        // each entry fetches once.
        await tester.tap(find.byKey(const Key('segment_tab_2')));
        await tester.pumpAndSettle();
        expect(streamRequests, hasLength(2));

        await tester.tap(find.byKey(const Key('segment_tab_1')));
        await tester.pumpAndSettle();
        expect(streamRequests, hasLength(3));
      },
    );

    // covers: SC-09-01-03
    testWidgets('opening the payment tracking page sends one stream request', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final streamRequests = _countPaymentStreamRequests(controller);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PaymentTrackingPage(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        streamRequests,
        hasLength(1),
        reason: 'the page and the stream widget it mounts must not both fetch',
      );
    });

    test(
      'a superseded payment stream response does not overwrite the newer one',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() => ApiClient.transport = originalTransport);
        final slowResponse = Completer<void>();
        ApiClient.transport = MockClient((request) async {
          if (request.url.queryParameters['search'] == 'slow') {
            await slowResponse.future;
            return _paymentStreamResponse(totalCount: 1);
          }
          return _paymentStreamResponse(totalCount: 2);
        });
        final networkController = DashboardController(isTestMode: false);
        addTearDown(networkController.dispose);

        final slow = networkController.fetchPaymentStream(search: 'slow');
        final fast = networkController.fetchPaymentStream(search: 'fast');
        await fast;
        slowResponse.complete();
        await slow;

        expect(networkController.paymentStream, isNotNull);
        expect(
          networkController.paymentStream!.totalCount,
          2,
          reason: 'the response of the superseded request must be ignored',
        );
        expect(networkController.paymentStreamError, isNull);
        expect(networkController.isPaymentStreamLoading, isFalse);
      },
    );

    // covers: SC-13-04-17
    test(
      'recordManualPayment refreshes site overview so unit shows as paid',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() {
          ApiClient.clearSession();
          ApiClient.transport = originalTransport;
        });
        ApiClient.clearSession();
        var unitPaid = false;

        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'access',
                'refresh_token': 'refresh',
                'token_type': 'Bearer',
                'expires_in': 900,
                'user': {
                  'id': '7',
                  'full_name': 'Site Manager',
                  'email': 'manager@sitepulse.test',
                  'phone': '',
                  'role': 'SITE_MANAGER',
                  'site_id': '1',
                  'unit_id': '',
                  'auth_provider': 'LOCAL',
                  'must_change_password': false,
                  'permissions': const <String>[],
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/site-admin/overview') {
            return http.Response(
              jsonEncode({
                'site_id': '1',
                'site_name': 'Test Site',
                'available_periods': ['Aralık 2026'],
                'selected_period': 'Aralık 2026',
                'flats': [
                  {
                    'id': '2',
                    'block': 'A',
                    'unit_no': 2,
                    'resident_name': 'Ali Avaz',
                    'amount_due': unitPaid ? '0.00' : '1800.00',
                    'billed_amount': '1800.00',
                    'collected_amount': unitPaid ? '1800.00' : '0.00',
                    'advance_balance': '0.00',
                    'days_overdue': 0,
                    'is_paid': unitPaid,
                    'paid_date_str': unitPaid ? 'Ödendi' : null,
                  },
                ],
                'summary': {
                  'total_expected': '1800.00',
                  'total_collected': unitPaid ? '1800.00' : '0.00',
                  'total_overdue_with_interest': unitPaid ? '0.00' : '1800.00',
                  'total_advance_balance': '0.00',
                  'paid_units_count': unitPaid ? 1 : 0,
                  'overdue_units_count': unitPaid ? 0 : 1,
                  'total_units_count': 1,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/payments/record-manual') {
            unitPaid = true;
            return http.Response(
              jsonEncode({
                'id': 2,
                'site_id': '1',
                'unit_id': '2',
                'receipt_number': 'TAH-2026-000002',
                'sequence_number': 2,
                'payer_name': 'Ali Avaz',
                'payer_role': 'OWNER',
                'total_amount': '1800.00',
                'payment_channel': 'MANUAL_CASH',
                'allocated_principal': '1800.00',
                'allocated_penalty': '0.00',
                'allocated_advance': '0.00',
                'is_rent_offset_eligible': false,
                'verification_hash': 'abc',
                'issued_at': DateTime.now().toIso8601String(),
              }),
              201,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/payments/stream') {
            return _paymentStreamResponse(totalCount: 1);
          }
          if (request.url.path == '/api/v1/payments/debt-aging') {
            return http.Response(
              jsonEncode({
                'as_of_date': '2026-12-02',
                'total_units': 1,
                'grand_total': '0.00',
                'total_penalty': '0.00',
                'brackets': <Object>[],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final networkController = DashboardController(isTestMode: false);
        addTearDown(networkController.dispose);
        await pumpEventQueue();
        expect(
          await networkController.loginWithPassword(
            'manager@sitepulse.test',
            'Pass1!',
          ),
          isTrue,
        );
        await networkController.fetchSiteManagerOverview(siteId: '1');

        expect(networkController.currentMonthFlats.single.isPaid, isFalse);

        final receipt = await networkController.recordManualPayment(
          unitId: '2',
          amount: Decimal.parse('1800.00'),
          payerName: 'Ali Avaz',
          payerRole: 'OWNER',
          paymentChannel: 'MANUAL_CASH',
        );

        expect(receipt, isNotNull);
        expect(networkController.currentMonthFlats.single.isPaid, isTrue);
        expect(networkController.currentMonthSummary.paidUnitsCount, 1);
      },
    );

    // covers: SC-13-04-20
    testWidgets('November row pays the exact owner debt and refreshes', (
      tester,
    ) async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      Map<String, dynamic>? posted;

      ApiClient.transport = MockClient((request) async {
        if (request.url.path.endsWith('/occupancy-state')) {
          return siteOccupancyResponse();
        }
        if (request.url.path == '/api/v1/auth/login') {
          return _siteManagerLoginResponse();
        }
        if (request.url.path == '/api/v1/site-admin/overview') {
          return _siteManagerOverviewResponse(
            selectedPeriod: 'Kasım 2026',
            isPaid: posted != null,
            amountDue: posted == null ? '400.00' : '0.00',
            collectableDueIds: posted == null
                ? {
                    'OWNER': ['67'],
                  }
                : {},
          );
        }
        if (request.url.path == '/api/v1/payments/record-manual') {
          posted = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 14,
              'site_id': '1',
              'unit_id': '2',
              'receipt_number': 'TAH-2026-000014',
              'sequence_number': 14,
              'payer_name': 'Daire Sakini',
              'payer_role': 'OWNER',
              'total_amount': '400.00',
              'payment_channel': 'MANUAL_CASH',
              'allocated_principal': '400.00',
              'allocated_penalty': '0.00',
              'allocated_advance': '0.00',
                'allocation_breakdown': [
                  {
                    'due_id': '67',
                    'period': 'Kasım 2026',
                    'principal_paid': '400.00',
                    'penalty_paid': '0.00',
                  },
                ],
              'is_rent_offset_eligible': false,
              'verification_hash': 'test',
              'issued_at': '2026-11-15T10:00:00Z',
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/v1/payments/stream') {
          return _paymentStreamResponse(totalCount: 1);
        }
        if (request.url.path == '/api/v1/payments/debt-aging') {
          return _emptyDebtAgingResponse();
        }
        return http.Response('[]', 200);
      });
      final network = (await tester.runAsync(() async {
        final controller = await _loggedInNetworkSiteManager();
        await controller.fetchSiteManagerOverview(
          siteId: '1',
          period: 'Kasım 2026',
          includeAncillaryData: false,
        );
        return controller;
      }))!;
      addTearDown(network.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: network,
              builder: (_, _) => SingleChildScrollView(
                child: DuesManagementView(controller: network),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final collect = find.byKey(const Key('dues_collect_2'));
      await tester.ensureVisible(collect);
      await tester.tap(collect);
      await tester.pumpAndSettle();
      expect(find.text('Kasım 2026 · A Blok D:2'), findsOneWidget);
      expect(find.text('Kat Maliki'), findsOneWidget);
      expect(find.text('400,00'), findsOneWidget);

      await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
      await tester.pumpAndSettle();

      expect(posted?['unit_id'], '2');
      expect(posted?['amount'], '400.00');
      expect(posted?['payer_role'], 'OWNER');
      expect(posted?['designation'], {
        'periods': ['Kasım 2026'],
        'due_ids': ['67'],
        'exact': true,
      });
      expect(network.currentMonthFlats.single.amountDue, Decimal.zero);
      expect(network.currentMonthFlats.single.isPaid, isTrue);
      expect(collect, findsNothing);
    });

    // covers: SC-09-01-05
    test(
      'payment refresh preserves a period switch that is still loading',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() {
          ApiClient.clearSession();
          ApiClient.transport = originalTransport;
        });
        ApiClient.clearSession();
        final paymentStarted = Completer<void>();
        final releasePayment = Completer<void>();
        final periodOverviewStarted = Completer<void>();
        final releasePeriodOverview = Completer<void>();
        var delayNextNovemberOverview = false;
        var novemberOverviewCount = 0;

        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login')
            return _siteManagerLoginResponse();
          if (request.url.path == '/api/v1/site-admin/overview') {
            final requestedPeriod = request.url.queryParameters['period'];
            if (requestedPeriod == 'November 2026') {
              novemberOverviewCount++;
              if (delayNextNovemberOverview) {
                delayNextNovemberOverview = false;
                periodOverviewStarted.complete();
                await releasePeriodOverview.future;
                return _siteManagerOverviewResponse(
                  selectedPeriod: 'November 2026',
                );
              }
              return _siteManagerOverviewResponse(
                isPaid: true,
                selectedPeriod: 'November 2026',
              );
            }
            return _siteManagerOverviewResponse(selectedPeriod: 'October 2026');
          }
          if (request.url.path == '/api/v1/payments/record-manual') {
            paymentStarted.complete();
            await releasePayment.future;
            return http.Response(
              jsonEncode({
                'id': 2,
                'site_id': '1',
                'unit_id': '2',
                'receipt_number': 'TAH-2026-000002',
                'sequence_number': 2,
                'payer_name': 'Ali Avaz',
                'payer_role': 'OWNER',
                'total_amount': '1800.00',
                'payment_channel': 'MANUAL_CASH',
                'allocated_principal': '1800.00',
                'allocated_penalty': '0.00',
                'allocated_advance': '0.00',
                'is_rent_offset_eligible': false,
                'verification_hash': 'abc',
                'issued_at': DateTime.now().toIso8601String(),
              }),
              201,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/payments/stream') {
            return _paymentStreamResponse(totalCount: 1);
          }
          if (request.url.path == '/api/v1/payments/debt-aging') {
            return _emptyDebtAgingResponse();
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final networkController = await _loggedInNetworkSiteManager();
        addTearDown(networkController.dispose);
        await networkController.fetchSiteManagerOverview(
          siteId: '1',
          period: 'October 2026',
          includeAncillaryData: false,
        );

        final payment = networkController.recordManualPayment(
          unitId: '2',
          amount: Decimal.parse('1800.00'),
          payerName: 'Ali Avaz',
          payerRole: 'OWNER',
          paymentChannel: 'MANUAL_CASH',
          siteId: '1',
        );
        await paymentStarted.future;

        delayNextNovemberOverview = true;
        networkController.setSelectedDuesMonth('November 2026');
        await periodOverviewStarted.future;

        releasePayment.complete();
        expect(await payment, isNotNull);
        expect(novemberOverviewCount, 2);
        expect(networkController.selectedDuesMonth, 'November 2026');
        expect(networkController.currentMonthFlats.single.isPaid, isTrue);

        releasePeriodOverview.complete();
        await pumpEventQueue();
        expect(networkController.selectedDuesMonth, 'November 2026');
        expect(networkController.currentMonthFlats.single.isPaid, isTrue);
      },
    );

    // covers: SC-10-04-03
    test(
      'executeInterLedgerTransfer refreshes the overview advance balance',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() {
          ApiClient.clearSession();
          ApiClient.transport = originalTransport;
        });
        ApiClient.clearSession();
        var advanceBalance = '3500.00';
        var overviewRequestCount = 0;
        var ancillaryRequestCount = 0;
        const ancillaryPaths = {
          '/api/v1/registration/pending',
          '/api/v1/site-admin/bank-account/1',
          '/api/v1/bank/statements/reconciliation-queue',
          '/api/v1/site-admin/house-types',
          '/api/v1/site-admin/blocks',
          '/api/v1/site-admin/home-owners',
        };

        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login')
            return _siteManagerLoginResponse();
          if (request.url.path == '/api/v1/site-admin/overview') {
            overviewRequestCount++;
            return _siteManagerOverviewResponse(advanceBalance: advanceBalance);
          }
          if (request.url.path == '/api/v1/payments/inter-ledger-transfer') {
            advanceBalance = '1000.00';
            return http.Response(
              jsonEncode({
                'success': true,
                'receipt_number': 'TAH-2026-000103',
                'remaining_advance_balance': advanceBalance,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/payments/stream') {
            return _paymentStreamResponse(totalCount: 1);
          }
          if (request.url.path == '/api/v1/payments/debt-aging') {
            return _emptyDebtAgingResponse();
          }
          if (ancillaryPaths.contains(request.url.path))
            ancillaryRequestCount++;
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final networkController = await _loggedInNetworkSiteManager();
        addTearDown(networkController.dispose);
        await networkController.fetchSiteManagerOverview(siteId: '1');
        await pumpEventQueue();
        final overviewRequestsBeforeTransfer = overviewRequestCount;
        final ancillaryRequestsBeforeTransfer = ancillaryRequestCount;
        expect(
          networkController.currentMonthFlats.single.advanceBalance,
          Decimal.parse('3500.00'),
        );

        final result = await networkController.executeInterLedgerTransfer(
          unitId: '2',
          amount: Decimal.parse('2500.00'),
          siteId: '1',
        );

        expect(result?['success'], isTrue);
        expect(overviewRequestCount, overviewRequestsBeforeTransfer + 1);
        expect(ancillaryRequestCount, ancillaryRequestsBeforeTransfer);
        expect(
          networkController.currentMonthFlats.single.advanceBalance,
          Decimal.parse('1000.00'),
        );
        expect(
          networkController.currentMonthSummary.totalAdvanceBalance,
          Decimal.parse('1000.00'),
        );
      },
    );

    // covers: SC-09-01-04
    test('a superseded site overview response cannot overwrite the latest response', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      final olderPendingStarted = Completer<void>();
      final olderPendingRegistrations = Completer<void>();
      final olderOverviewStarted = Completer<void>();
      final olderOverviewResponse = Completer<void>();
      var delayNextPendingRegistration = false;
      var delayNextOverviewResponse = false;
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login')
          return _siteManagerLoginResponse();
        if (request.url.path == '/api/v1/site-admin/overview') {
          if (request.url.queryParameters['period'] == 'October 2026') {
            if (delayNextOverviewResponse) {
              delayNextOverviewResponse = false;
              olderOverviewStarted.complete();
              await olderOverviewResponse.future;
            }
            return _siteManagerOverviewResponse(selectedPeriod: 'October 2026');
          }
          return _siteManagerOverviewResponse(
            isPaid: true,
            selectedPeriod: 'November 2026',
          );
        }
        if (request.url.path == '/api/v1/registration/pending' &&
            delayNextPendingRegistration) {
          delayNextPendingRegistration = false;
          olderPendingStarted.complete();
          await olderPendingRegistrations.future;
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final networkController = await _loggedInNetworkSiteManager();
      addTearDown(networkController.dispose);
      await pumpEventQueue();
      delayNextPendingRegistration = true;
      final olderFetch = networkController.fetchSiteManagerOverview(
        siteId: '1',
        period: 'October 2026',
      );
      await olderPendingStarted.future;
      final newerFetch = networkController.fetchSiteManagerOverview(
        siteId: '1',
        period: 'November 2026',
      );

      await newerFetch;
      olderPendingRegistrations.complete();
      await olderFetch;

      expect(networkController.selectedDuesMonth, 'November 2026');
      expect(networkController.currentMonthFlats.single.isPaid, isTrue);
      expect(networkController.currentMonthSummary.paidUnitsCount, 1);

      delayNextOverviewResponse = true;
      final olderOverviewFetch = networkController.fetchSiteManagerOverview(
        siteId: '1',
        period: 'October 2026',
        includeAncillaryData: false,
      );
      await olderOverviewStarted.future;
      await networkController.fetchSiteManagerOverview(
        siteId: '1',
        period: 'November 2026',
        includeAncillaryData: false,
      );
      olderOverviewResponse.complete();
      await olderOverviewFetch;

      expect(networkController.selectedDuesMonth, 'November 2026');
      expect(networkController.currentMonthFlats.single.isPaid, isTrue);
      expect(networkController.currentMonthSummary.paidUnitsCount, 1);
    });

    // covers: SC-09-01-06
    test(
      'stale overview stops before requesting more ancillary site data',
      () async {
        final originalTransport = ApiClient.transport;
        addTearDown(() {
          ApiClient.clearSession();
          ApiClient.transport = originalTransport;
        });
        ApiClient.clearSession();
        final bankAccountStarted = Completer<void>();
        final releaseBankAccount = Completer<void>();
        var delayBankAccount = false;
        var staleAncillaryRequestCount = 0;
        const laterAncillaryPaths = {
          '/api/v1/bank/statements/reconciliation-queue',
          '/api/v1/site-admin/house-types',
          '/api/v1/site-admin/blocks',
          '/api/v1/site-admin/home-owners',
        };
        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login')
            return _siteManagerLoginResponse();
          if (request.url.path == '/api/v1/site-admin/overview') {
            final siteId = request.url.queryParameters['site_id'] ?? '1';
            return _siteManagerOverviewResponse(siteId: siteId);
          }
          if (request.url.path == '/api/v1/registration/pending') {
            return http.Response(
              '[]',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/site-admin/bank-account/1' &&
              delayBankAccount) {
            delayBankAccount = false;
            bankAccountStarted.complete();
            await releaseBankAccount.future;
            return http.Response('', 404);
          }
          if (laterAncillaryPaths.contains(request.url.path))
            staleAncillaryRequestCount++;
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final networkController = await _loggedInNetworkSiteManager();
        addTearDown(networkController.dispose);
        await pumpEventQueue();
        staleAncillaryRequestCount = 0;
        delayBankAccount = true;

        final staleOverview = networkController.fetchSiteManagerOverview(
          siteId: '1',
        );
        await bankAccountStarted.future;
        await networkController.fetchSiteManagerOverview(
          siteId: '2',
          includeAncillaryData: false,
        );
        releaseBankAccount.complete();
        await staleOverview;

      expect(networkController.currentManagedSite?.id, '2');
      expect(staleAncillaryRequestCount, 0);
    });

    // covers: SC-09-01-07
    test('late ancillary response cannot overwrite the newer site bank account', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      final oldBankAccountStarted = Completer<void>();
      final releaseOldBankAccount = Completer<void>();
      var delayOldBankAccount = false;
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') return _siteManagerLoginResponse();
        if (request.url.path == '/api/v1/site-admin/overview') {
          final siteId = request.url.queryParameters['site_id'] ?? '1';
          return _siteManagerOverviewResponse(siteId: siteId);
        }
        if (request.url.path == '/api/v1/registration/pending') {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path.startsWith('/api/v1/site-admin/bank-account/')) {
          final siteId = request.url.path.split('/').last;
          if (siteId == '1' && delayOldBankAccount) {
            delayOldBankAccount = false;
            oldBankAccountStarted.complete();
            await releaseOldBankAccount.future;
          }
          return http.Response(
            jsonEncode({
              'id': 'bank-$siteId',
              'site_id': siteId,
              'bank_code': 'TEST',
              'bank_name': 'Bank $siteId',
              'iban': 'TR000000000000000000000001',
              'account_holder': 'Site $siteId',
              'statement_format': 'CSV',
              'updated_at': '2026-12-04T00:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final networkController = await _loggedInNetworkSiteManager();
      addTearDown(networkController.dispose);
      await pumpEventQueue();
      delayOldBankAccount = true;

      final oldOverview = networkController.fetchSiteManagerOverview(siteId: '1');
      await oldBankAccountStarted.future;
      await networkController.fetchSiteManagerOverview(siteId: '2');
      releaseOldBankAccount.complete();
      await oldOverview;

      expect(networkController.currentManagedSite?.id, '2');
      expect(networkController.siteBankAccount?.siteId, '2');
      expect(networkController.siteBankAccount?.bankName, 'Bank 2');
    });

    // covers: SC-09-01-11
    test('site change clears the previous resident-directory error', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') return _siteManagerLoginResponse();
        if (request.url.path == '/api/v1/site-admin/overview') {
          final siteId = request.url.queryParameters['site_id'] ?? '1';
          return _siteManagerOverviewResponse(siteId: siteId);
        }
        if (request.url.path == '/api/v1/registration/pending') {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path.startsWith('/api/v1/site-admin/bank-account/')) return http.Response('', 404);
        if (request.url.path == '/api/v1/site-admin/home-owners') {
          final siteId = request.url.queryParameters['site_id'] ?? '1';
          return siteId == '1' ? http.Response('directory unavailable', 503) : http.Response('[]', 200);
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final networkController = await _loggedInNetworkSiteManager();
      addTearDown(networkController.dispose);
      await networkController.fetchSiteManagerOverview(siteId: '1');
      expect(networkController.homeOwnersError, isNotNull);

      await networkController.fetchSiteManagerOverview(
        siteId: '2',
        includeAncillaryData: false,
      );
      expect(networkController.currentManagedSite?.id, '2');
      expect(networkController.homeOwnersError, isNull);
    });

    // covers: SC-09-01-08
    test('stale home-owner response cannot replace the current site directory', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      final oldDirectoryStarted = Completer<void>();
      final releaseOldDirectory = Completer<void>();
      final currentDirectoryStarted = Completer<void>();
      final releaseCurrentDirectory = Completer<void>();
      final supersededDirectoryStarted = Completer<void>();
      final releaseSupersededDirectory = Completer<void>();
      var delayOldDirectory = false;
      var delayCurrentDirectory = false;
      var delaySupersededDirectory = false;

      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') return _siteManagerLoginResponse();
        if (request.url.path == '/api/v1/site-admin/overview') {
          final siteId = request.url.queryParameters['site_id'] ?? '1';
          return _siteManagerOverviewResponse(siteId: siteId);
        }
        if (request.url.path == '/api/v1/registration/pending') {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path.startsWith('/api/v1/site-admin/bank-account/')) {
          return http.Response('', 404);
        }
        if (request.url.path == '/api/v1/site-admin/home-owners') {
          final siteId = request.url.queryParameters['site_id'] ?? '1';
          if (siteId == '1' && delayOldDirectory) {
            delayOldDirectory = false;
            oldDirectoryStarted.complete();
            await releaseOldDirectory.future;
          } else if (siteId == '1' && delaySupersededDirectory) {
            delaySupersededDirectory = false;
            supersededDirectoryStarted.complete();
            await releaseSupersededDirectory.future;
          } else if (siteId == '2' && delayCurrentDirectory) {
            delayCurrentDirectory = false;
            currentDirectoryStarted.complete();
            await releaseCurrentDirectory.future;
          }
          return http.Response(
            jsonEncode([
              {
                'unit_id': 'unit-$siteId',
                'site_id': siteId,
                'block': 'A',
                'unit_no': 1,
                'owner_full_name': 'Resident $siteId',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final networkController = await _loggedInNetworkSiteManager();
      addTearDown(networkController.dispose);
      await pumpEventQueue();
      delayOldDirectory = true;

      final oldOverview = networkController.fetchSiteManagerOverview(siteId: '1');
      await oldDirectoryStarted.future;
      delayCurrentDirectory = true;
      final currentOverview = networkController.fetchSiteManagerOverview(siteId: '2');
      await currentDirectoryStarted.future;

      expect(networkController.isLoadingHomeOwners, isTrue);
      expect(networkController.homeOwners, isEmpty);
      releaseCurrentDirectory.complete();
      await currentOverview;
      expect(networkController.homeOwners.single.ownerFullName, 'Resident 2');

      releaseOldDirectory.complete();
      await oldOverview;
      expect(networkController.homeOwners.single.ownerFullName, 'Resident 2');
      expect(networkController.isLoadingHomeOwners, isFalse);

      delaySupersededDirectory = true;
      final supersededDirectory = networkController.fetchSiteManagerOverview(siteId: '1');
      await supersededDirectoryStarted.future;
      await networkController.fetchSiteManagerOverview(
        siteId: '2',
        includeAncillaryData: false,
      );
      expect(networkController.isLoadingHomeOwners, isFalse);
      releaseSupersededDirectory.complete();
      await supersededDirectory;
      expect(networkController.isLoadingHomeOwners, isFalse);
    });
  });
}

Future<DashboardController> _loggedInNetworkSiteManager() async {
  final controller = DashboardController(isTestMode: false);
  await pumpEventQueue();
  expect(
    await controller.loginWithPassword('manager@sitepulse.test', 'Pass1!'),
    isTrue,
  );
  return controller;
}

http.Response _siteManagerLoginResponse() => http.Response(
  jsonEncode({
    'access_token': 'access',
    'refresh_token': 'refresh',
    'token_type': 'Bearer',
    'expires_in': 900,
    'user': {
      'id': '7',
      'full_name': 'Site Manager',
      'email': 'manager@sitepulse.test',
      'phone': '',
      'role': 'SITE_MANAGER',
      'site_id': '1',
      'unit_id': '',
      'auth_provider': 'LOCAL',
      'must_change_password': false,
      'permissions': const <String>[],
    },
  }),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _siteManagerOverviewResponse({
  bool isPaid = false,
  String advanceBalance = '0.00',
  String amountDue = '1800.00',
  Map<String, List<String>> collectableDueIds = const {},
  String selectedPeriod = 'Aralık 2026',
  String siteId = '1',
}) => http.Response(
  jsonEncode({
    'site_id': siteId,
    'site_name': 'Test Site',
    'available_periods': [selectedPeriod],
    'selected_period': selectedPeriod,
    'flats': [
      {
        'id': '2',
        'block': 'A',
        'unit_no': 2,
        'resident_name': 'Ali Avaz',
        'amount_due': isPaid ? '0.00' : amountDue,
        'billed_amount': amountDue,
        'collected_amount': isPaid ? amountDue : '0.00',
        'collectable_due_ids': collectableDueIds,
        'advance_balance': advanceBalance,
        'days_overdue': 0,
        'is_paid': isPaid,
        'paid_date_str': isPaid ? 'Ödendi' : null,
      },
    ],
    'summary': {
      'total_expected': '1800.00',
      'total_collected': isPaid ? '1800.00' : '0.00',
      'total_overdue_with_interest': isPaid ? '0.00' : '1800.00',
      'total_advance_balance': advanceBalance,
      'paid_units_count': isPaid ? 1 : 0,
      'overdue_units_count': isPaid ? 0 : 1,
      'total_units_count': 1,
    },
  }),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _emptyDebtAgingResponse() => http.Response(
  jsonEncode({
    'as_of_date': '2026-12-02',
    'total_units': 1,
    'grand_total': '0.00',
    'total_penalty': '0.00',
    'brackets': <Object>[],
  }),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _paymentStreamResponse({required int totalCount}) =>
    http.Response(
      jsonEncode({
        'entries': <Object>[],
        'total_volume': '0.00',
        'settled_volume': '0.00',
        'unmatched_volume': '0.00',
        'total_count': totalCount,
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

/// Counts `/api/v1/payments/stream` requests for [controller] by switching it to
/// the network path with a recording transport. Returns the live request list.
List<http.Request> _countPaymentStreamRequests(DashboardController controller) {
  final originalTransport = ApiClient.transport;
  addTearDown(() => ApiClient.transport = originalTransport);
  final requests = <http.Request>[];
  ApiClient.transport = MockClient((request) async {
    if (request.url.path == '/api/v1/payments/stream') {
      requests.add(request);
      return _paymentStreamResponse(totalCount: 0);
    }
    return http.Response(
      '[]',
      200,
      headers: {'content-type': 'application/json'},
    );
  });
  // Test mode answers the stream locally, so the network path is required to
  // observe the requests.
  controller.isTestMode = false;
  return requests;
}
