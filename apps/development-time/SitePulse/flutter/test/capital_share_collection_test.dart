@Tags(['finance', 'ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_projects_view.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

http.Response _jsonResponse(Object? body, [int statusCode = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  testWidgets(
    'missing exact-selection unit never previews or records another unit',
    (tester) async {
      final previous = ApiClient.transport;
      final requests = <String>[];
      ApiClient.transport = MockClient((request) async {
        requests.add(request.url.path);
        return _jsonResponse({});
      });
      final controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.residentsController.homeOwners = [
        HomeOwnerItem.fromJson({
          'unit_id': 'other',
          'block': 'A',
          'unit_no': 1,
        }),
      ];
      addTearDown(() {
        controller.dispose();
        ApiClient.transport = previous;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                  context,
                  controller: controller,
                  initialUnitId: 'missing',
                  initialRole: 'OWNER',
                  initialDueIds: const ['due-1'],
                  targetExpenseType: 'CAPITAL_DUES',
                ),
                child: const Text('Collect'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Collect'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Lütfen yenileyip tekrar deneyin'),
        findsOneWidget,
      );
      expect(find.text('Manuel Tahsilat Girişi'), findsNothing);
      expect(
        requests.where((path) => path.contains('/payments/record-manual')),
        isEmpty,
      );
    },
  );

  group('#1987 capital share accrued debt collection', () {
    test('UnitCapitalShareItem.currentOwnerAccruedDebt excludes future unaccrued installments', () {
      final singleOwnerWithFuture = UnitCapitalShareItem(
        unitId: 'u7',
        block: 'A',
        unitNumber: 7,
        ownerName: 'Ayşe Kaya',
        landShare: 24,
        totalProjectShare: Decimal.parse('15000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.zero,
        remainingDebt: Decimal.parse('15000.00'),
        isSettled: false,
      );
      expect(singleOwnerWithFuture.currentOwnerAccruedDebt, Decimal.parse('5000.00'));

      final partiallyPaid = UnitCapitalShareItem(
        unitId: 'u7',
        block: 'A',
        unitNumber: 7,
        ownerName: 'Ayşe Kaya',
        landShare: 24,
        totalProjectShare: Decimal.parse('15000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.parse('1250.25'),
        remainingDebt: Decimal.parse('13749.75'),
        isSettled: false,
      );
      expect(partiallyPaid.currentOwnerAccruedDebt, Decimal.parse('3749.75'));

      final previousOwnerAccruedOnly = UnitCapitalShareItem(
        unitId: 'u2',
        block: 'A',
        unitNumber: 2,
        ownerName: 'Yeni Malik',
        previousOwnerName: 'Eski Malik',
        previousOwnerShare: Decimal.parse('5000.00'),
        previousOwnerPaid: Decimal.zero,
        landShare: 24,
        totalProjectShare: Decimal.parse('15000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.zero,
        remainingDebt: Decimal.parse('15000.00'),
        currentOwnerRemainingDebt: Decimal.parse('10000.00'),
        isSettled: false,
      );
      expect(previousOwnerAccruedOnly.currentOwnerAccruedDebt, Decimal.zero);

      final splitWithAccruedCurrent = UnitCapitalShareItem(
        unitId: 'u3',
        block: 'A',
        unitNumber: 3,
        ownerName: 'Yeni Malik',
        previousOwnerName: 'Eski Malik',
        previousOwnerShare: Decimal.parse('5000.00'),
        previousOwnerPaid: Decimal.parse('1000.00'),
        landShare: 24,
        totalProjectShare: Decimal.parse('15000.00'),
        totalAccrued: Decimal.parse('10000.00'),
        totalPaid: Decimal.parse('2500.00'),
        remainingDebt: Decimal.parse('12500.00'),
        currentOwnerRemainingDebt: Decimal.parse('8500.00'),
        isSettled: false,
      );
      expect(splitWithAccruedCurrent.currentOwnerAccruedDebt, Decimal.parse('3500.00'));

      final fromApi = UnitCapitalShareItem.fromJson({
        'unit_id': 'u7',
        'block': 'A',
        'unit_number': 7,
        'owner_name': 'Ayşe Kaya',
        'land_share': 24,
        'total_project_share': '15000.00',
        'total_accrued': '5476.19',
        'total_paid': '0.00',
        'remaining_debt': '15000.00',
        'current_owner_remaining_debt': '15000.00',
        'is_settled': false,
      });
      expect(fromApi.currentOwnerRemainingDebt, Decimal.parse('15000.00'));
      expect(fromApi.currentOwnerAccruedDebt, Decimal.parse('5476.19'));
    });

    test('ApiPaymentsRepository sends CAPITAL_DUES designation without exact flag', () async {
      final previous = ApiClient.transport;
      final bodies = <String, Map<String, dynamic>>{};
      ApiClient.transport = MockClient((request) async {
        bodies[request.url.path] = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path == '/api/v1/payments/record-manual/preview') {
          return _jsonResponse({
            'items': const <Object>[],
            'advance': '0.00',
            'excess': '0.00',
          });
        }
        return _jsonResponse({
          'id': 1,
          'site_id': 'site-1',
          'unit_id': 'u7',
          'receipt_number': 'TAH-2026-000001',
          'sequence_number': 1,
          'payer_name': 'Ayşe Kaya',
          'payer_role': 'OWNER',
          'total_amount': '5000.00',
          'payment_channel': 'MANUAL_CASH',
          'allocated_principal': '5000.00',
          'allocated_penalty': '0.00',
          'allocated_advance': '0.00',
          'verification_hash': 'hash',
          'issued_at': '2026-11-19T10:00:00Z',
        }, 201);
      });
      addTearDown(() => ApiClient.transport = previous);

      final repo = ApiPaymentsRepository(
        client: SitePulseApiClient.shared,
        paymentsPhase3Repository: ApiPaymentsPhase3Repository(
          client: SitePulseApiClient.shared,
        ),
      );
      await repo.previewManualPayment(
        siteId: 'site-1',
        unitId: 'u7',
        amount: Decimal.parse('5000.00'),
        payerName: '',
        payerRole: 'OWNER',
        paymentChannel: 'MANUAL_CASH',
        targetExpenseType: 'CAPITAL_DUES',
        settlesOwnerCapitalDues: false,
      );
      await repo.recordManualPayment(
        siteId: 'site-1',
        unitId: 'u7',
        amount: Decimal.parse('5000.00'),
        payerName: '',
        payerRole: 'OWNER',
        paymentChannel: 'MANUAL_CASH',
        targetExpenseType: 'CAPITAL_DUES',
        settlesOwnerCapitalDues: false,
      );

      for (final path in [
        '/api/v1/payments/record-manual/preview',
        '/api/v1/payments/record-manual',
      ]) {
        final body = bodies[path]!;
        expect(body['amount'], '5000.00');
        expect(body['payer_role'], 'OWNER');
        expect(body['designation'], {'expense_type': 'CAPITAL_DUES'});
      }
    });

    testWidgets(
      'Tahsil Et prefills only accrued open capital debt and designates CAPITAL_DUES when future installments exist',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final previous = ApiClient.transport;
        final previewRequests = <Map<String, dynamic>>[];
        final recordRequests = <Map<String, dynamic>>[];

        ApiClient.transport = MockClient((request) async {
          final path = request.url.path;
          if (path == '/api/v1/capital-projects') {
            return _jsonResponse([
              {
                'id': 'cp-1',
                'site_id': 'site-1',
                'title': 'Dış Cephe Yalıtım',
                'category': 'FACADE_INSULATION',
                'total_budget': '105000.00',
                'allocation_basis': 'BY_LAND_SHARE',
                'target_start_date': '2026-11-01',
                'status': 'ACTIVE',
                'collected_amount': '0.00',
                'disbursed_amount': '0.00',
                'remaining_fund_balance': '0.00',
                'total_units_count': 7,
                'installments_count': 3,
                'created_at': '2026-11-01T10:00:00Z',
              },
            ]);
          }
          if (path == '/api/v1/capital-projects/cp-1/installments') {
            return _jsonResponse([
              {
                'id': 'inst-1',
                'project_id': 'cp-1',
                'installment_number': 1,
                'total_installments': 3,
                'due_date': '2026-11-30',
                'installment_budget': '35000.00',
                'percentage': '33.34',
                'is_accrued': true,
              },
              {
                'id': 'inst-2',
                'project_id': 'cp-1',
                'installment_number': 2,
                'total_installments': 3,
                'due_date': '2026-12-31',
                'installment_budget': '35000.00',
                'percentage': '33.33',
                'is_accrued': false,
              },
              {
                'id': 'inst-3',
                'project_id': 'cp-1',
                'installment_number': 3,
                'total_installments': 3,
                'due_date': '2027-01-31',
                'installment_budget': '35000.00',
                'percentage': '33.33',
                'is_accrued': false,
              },
            ]);
          }
          if (path == '/api/v1/capital-projects/cp-1/unit-shares') {
            return _jsonResponse([
              {
                'unit_id': 'u7',
                'block': 'A',
                'unit_number': 7,
                'owner_name': 'Ayşe Kaya',
                'land_share': 24,
                'total_project_share': '15000.00',
                'total_accrued': '5000.00',
                'total_paid': '0.00',
                'remaining_debt': '15000.00',
                'current_owner_remaining_debt': '15000.00',
                'current_owner_due_ids': ['current-project-current-owner'],
                'is_settled': false,
              },
              {
                'unit_id': 'u2',
                'block': 'A',
                'unit_number': 2,
                'owner_name': 'Yeni Malik',
                'previous_owner_name': 'Eski Malik',
                'previous_owner_share': '5000.00',
                'previous_owner_paid': '0.00',
                'land_share': 24,
                'total_project_share': '15000.00',
                'total_accrued': '5000.00',
                'total_paid': '0.00',
                'remaining_debt': '15000.00',
                'current_owner_remaining_debt': '10000.00',
                'is_settled': false,
              },
            ]);
          }
          if (path == '/api/v1/capital-projects/cp-1/disbursements') {
            return _jsonResponse(const <Object>[]);
          }
          if (path == '/api/v1/site-admin/home-owners') {
            return _jsonResponse([
              {
                'unit_id': 'u7',
                'block': 'A',
                'unit_no': 7,
                'owner_name': 'Ayşe Kaya',
                'is_tenant_occupied': false,
              },
              {
                'unit_id': 'u2',
                'block': 'A',
                'unit_no': 2,
                'owner_name': 'Yeni Malik',
                'tenant_name': 'Selin Demir',
                'is_tenant_occupied': true,
              },
            ]);
          }
          if (path.endsWith('/occupancy-state')) {
            return _jsonResponse({'today': '2026-11-19T10:00:00Z'});
          }
          if (path == '/api/v1/payments/record-manual/preview') {
            previewRequests.add(jsonDecode(request.body) as Map<String, dynamic>);
            return _jsonResponse({
              'items': [
                {
                  'due_id': 'due-cap-1',
                  'period': 'Dış Cephe Yalıtım: Taksit 1/3',
                  'expense_type': 'CAPITAL_DUES',
                  'debtor_type': 'OWNER',
                  'applied_principal': '5000.00',
                  'applied_penalty': '0.00',
                  'remaining': '5000.00',
                },
              ],
              'advance': '0.00',
              'excess': '0.00',
            });
          }
          if (path == '/api/v1/payments/record-manual') {
            recordRequests.add(jsonDecode(request.body) as Map<String, dynamic>);
            return _jsonResponse({
              'id': 11,
              'site_id': 'site-1',
              'unit_id': 'u7',
              'receipt_number': 'TAH-2026-000011',
              'sequence_number': 11,
              'payer_name': 'Ayşe Kaya',
              'payer_role': 'OWNER',
              'total_amount': '5000.00',
              'payment_channel': 'MANUAL_CASH',
              'allocated_principal': '5000.00',
              'allocated_penalty': '0.00',
              'allocated_advance': '0.00',
              'allocation_breakdown': [
                {
                  'due_id': 'due-cap-1',
                  'period': 'Dış Cephe Yalıtım: Taksit 1/3',
                  'expense_type': 'CAPITAL_DUES',
                  'principal_paid': '5000.00',
                  'penalty_paid': '0.00',
                },
              ],
              'verification_hash': 'hash-11',
              'issued_at': '2026-11-19T10:00:00Z',
            }, 201);
          }
          if (path.startsWith('/api/v1/payments/receipt')) {
            return _jsonResponse({
              'id': 11,
              'site_id': 'site-1',
              'unit_id': 'u7',
              'receipt_number': 'TAH-2026-000011',
              'sequence_number': 11,
              'payer_name': 'Ayşe Kaya',
              'payer_role': 'OWNER',
              'total_amount': '5000.00',
              'payment_channel': 'MANUAL_CASH',
              'allocated_principal': '5000.00',
              'allocated_penalty': '0.00',
              'allocated_advance': '0.00',
              'verification_hash': 'hash-11',
              'issued_at': '2026-11-19T10:00:00Z',
            });
          }
          return _jsonResponse(const <String, Object?>{});
        });

        final site = TenantSiteItem(
          id: 'site-1',
          name: 'Test Sitesi',
          city: 'İstanbul',
          address: 'Test Sokak 1',
          status: 'ACTIVE',
          planType: 'BASIC',
          totalUnits: 7,
          monthlyCollectionVolume: Decimal.zero,
          adminName: 'Yönetici',
          adminEmail: 'manager@example.com',
          adminPhone: '+90 532 000 00 00',
        );
        final controller = DashboardController(
          startAuthenticated: true,
          isTestMode: false,
        )
          ..authSessionStore.userSession = UserSession(
            id: 'manager-1',
            fullName: 'Yönetici',
            email: 'manager@example.com',
            phone: '555-0100',
            role: UserRole.siteManager,
            siteName: 'Test Sitesi',
            unitName: '',
            authProvider: AuthProvider.local,
            permissions: PermissionScope.granted(['SITE_MANAGE']),
          )
          ..setManagedSitesForTesting(site, [site]);
        addTearDown(() {
          controller.dispose();
          ApiClient.transport = previous;
        });

        await controller.fetchCapitalProjects();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CapitalProjectsView(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Kat Malikleri (2)'));
        await tester.pumpAndSettle();

        // Unit u2 has only previous-owner accrued debt and unaccrued future debt.
        expect(find.byKey(const Key('btn_collect_unit_share_u2')), findsNothing);
        expect(find.byKey(const Key('btn_collect_unit_share_u7')), findsOneWidget);

        await tester.tap(find.byKey(const Key('btn_collect_unit_share_u7')));
        await tester.pumpAndSettle();

        expect(find.text('Manuel Tahsilat Girişi'), findsOneWidget);
        expect(find.textContaining('Demirbaş tahsilatı'), findsOneWidget);

        final amountField = tester.widget<SpMoneyFormField>(
          find.byType(SpMoneyFormField),
        );
        expect(amountField.controller?.text, '5.000,00');

        // Wait for preview debounce.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(previewRequests, hasLength(1));
        expect(previewRequests.single['amount'], '5000.00');
        expect(previewRequests.single['payer_role'], 'OWNER');
        expect(
          previewRequests.single['designation'],
          {
            'periods': [],
            'due_ids': ['current-project-current-owner'],
            'expense_type': 'CAPITAL_DUES',
            'exact': true,
          },
        );
        expect(find.textContaining('Ödenecek: ₺5.000,00'), findsOneWidget);
        expect(find.textContaining('Avansa aktarılacak'), findsNothing);

        await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
        await tester.pumpAndSettle();

        expect(recordRequests, hasLength(1));
        expect(recordRequests.single['unit_id'], 'u7');
        expect(recordRequests.single['amount'], '5000.00');
        expect(recordRequests.single['payer_role'], 'OWNER');
        expect(
          recordRequests.single['designation'],
          {
            'periods': [],
            'due_ids': ['current-project-current-owner'],
            'expense_type': 'CAPITAL_DUES',
            'exact': true,
          },
        );
      },
    );
  });
}
