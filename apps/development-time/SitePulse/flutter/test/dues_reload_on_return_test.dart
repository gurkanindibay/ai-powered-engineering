@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/components/reload_on_return.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

final _site = TenantSiteItem(
  id: 'site-1',
  name: 'Example Site',
  city: 'Istanbul',
  address: 'Example Street 1',
  status: 'ACTIVE',
  planType: 'BASIC',
  totalUnits: 1,
  monthlyCollectionVolume: Decimal.zero,
  adminName: 'Manager',
  adminEmail: 'manager@example.com',
  adminPhone: '555-0100',
);

void main() {
  // covers: SC-11-15-17
  // #2145: a waiver or refund approved on a pushed page, or before the tab was
  // opened, must not leave the earlier figures on screen.
  testWidgets('dues figures reload on open and after a covering page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paths = <String>[];
    ApiClient.transport = MockClient((request) async {
      paths.add(request.url.path);
      return http.Response(jsonEncode({}), 404, request: request);
    });
    int count(String part) => paths.where((p) => p.contains(part)).length;
    final controller = DashboardController(startAuthenticated: true)
      ..authSessionStore.userSession = UserSession(
        id: 'manager-1',
        fullName: 'Manager',
        email: 'manager@example.com',
        phone: '555-0100',
        role: UserRole.siteManager,
        siteName: 'Example Site',
        unitName: '',
        authProvider: AuthProvider.local,
        permissions: PermissionScope.granted(['SITE_MANAGE']),
      )
      ..setManagedSitesForTesting(_site, [_site]);
    addTearDown(controller.dispose);

    await tester.pumpAndSettle();
    final constructed = count('site-admin/overview');

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [reloadRouteObserver],
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesManagementView(
              controller: controller,
              initialSegment: 2,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final opened = count('site-admin/overview');
    expect(opened, constructed + 1);
    final workspace = count('collections/workspace');

    Navigator.of(tester.element(find.byType(DuesManagementView)))
        .push<void>(MaterialPageRoute(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();

    expect(count('site-admin/overview'), opened + 1);
    expect(count('collections/workspace'), workspace + 1);
  });

  // covers: SC-10-07-10
  testWidgets('capital projects reload after returning to the capital segment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final previous = ApiClient.transport;
    final paths = <String>[];
    ApiClient.transport = MockClient((request) async {
      paths.add(request.url.path);
      return http.Response(jsonEncode({}), 404, request: request);
    });
    int count(String part) => paths.where((p) => p.contains(part)).length;
    final controller = DashboardController(startAuthenticated: true)
      ..authSessionStore.userSession = UserSession(
        id: 'manager-1',
        fullName: 'Manager',
        email: 'manager@example.com',
        phone: '555-0100',
        role: UserRole.siteManager,
        siteName: 'Example Site',
        unitName: '',
        authProvider: AuthProvider.local,
        permissions: PermissionScope.granted(['SITE_MANAGE']),
      )
      ..setManagedSitesForTesting(_site, [_site]);
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previous;
    });

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [reloadRouteObserver],
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesManagementView(
              controller: controller,
              initialSegment: 4,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final opened = count('capital-projects');
    expect(opened, greaterThanOrEqualTo(1));

    Navigator.of(tester.element(find.byType(DuesManagementView)))
        .push<void>(MaterialPageRoute(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();

    expect(count('capital-projects'), opened + 1);
  });
}
