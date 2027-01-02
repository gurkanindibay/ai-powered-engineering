@Tags(['finance'])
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
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

http.Response _jsonResponse(Object? body, [int statusCode = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  // covers: SC-10-07-10
  testWidgets(
    'capital reserve refreshes when the screen is reopened after a collection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final previous = ApiClient.transport;
      var collected = '1250.00';
      var projectRequests = 0;
      ApiClient.transport = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/capital-projects') {
          projectRequests++;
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
              'collected_amount': collected,
              'disbursed_amount': '0.00',
              'remaining_fund_balance': collected,
              'total_units_count': 7,
              'installments_count': 3,
              'created_at': '2026-11-01T10:00:00Z',
            },
          ]);
        }
        if (path == '/api/v1/capital-projects/cp-1/installments' ||
            path == '/api/v1/capital-projects/cp-1/disbursements' ||
            path == '/api/v1/capital-projects/cp-1/unit-shares') {
          return _jsonResponse(const <Object>[]);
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
      expect(
        controller.capitalProjects.single.collectedAmount,
        Decimal.parse('1250.00'),
      );

      Widget screen() => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CapitalProjectsView(controller: controller),
          ),
        ),
      );

      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.text('₺1.250,00'), findsNWidgets(2));

      // A manual collection in Aidat Yönetimi raises the server-side figure.
      collected = '11250.00';

      // Navigating Home -> Demirbaş & Yatırım opens a fresh screen view while
      // the controller still holds the previous project list.
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await tester.pumpAndSettle();
      final beforeReopen = projectRequests;
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      expect(projectRequests, greaterThan(beforeReopen));
      expect(
        controller.capitalProjects.single.collectedAmount,
        Decimal.parse('11250.00'),
      );
      expect(find.text('₺11.250,00'), findsNWidgets(2));
    },
  );
}
