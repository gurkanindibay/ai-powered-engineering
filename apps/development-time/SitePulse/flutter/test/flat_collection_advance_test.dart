@Tags(['finance', 'ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues/dues_flats_section.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/components/sp_effective_date_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

http.Response _json(Object? body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

/// A server whose flat owes [owedOnEarlierDate] before today and 1522.50 now.
DashboardController _controller(
  WidgetTester tester,
  List<Map<String, dynamic>> previews, {
  String owedOnEarlierDate = '1522.50',
}) {
  final previous = ApiClient.transport;
  ApiClient.transport = MockClient((request) async {
    if (request.url.path.endsWith('/occupancy-state')) {
      return _json({'today': '2026-11-19T10:00:00Z'});
    }
    if (request.url.path == '/api/v1/site-admin/home-owners') {
      return _json([
        {'unit_id': 'u1', 'block': 'A', 'unit_no': 1, 'owner_name': 'Ayşe'},
        {'unit_id': 'u4', 'block': 'A', 'unit_no': 4, 'owner_name': 'Kaya'},
      ]);
    }
    if (request.url.path == '/api/v1/payments/record-manual/preview') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      previews.add(body);
      final amount = Decimal.parse(body['amount'] as String);
      final owed = Decimal.parse(
        body['payment_date'] == null ? '1522.50' : owedOnEarlierDate,
      );
      final over = amount > owed ? amount - owed : Decimal.zero;
      final exact = body['designation'] != null;
      return _json({
        'items': <Object?>[],
        'advance': exact ? '0.00' : over.toStringAsFixed(2),
        'excess': exact ? over.toStringAsFixed(2) : '0.00',
      });
    }
    return _json(<Object?>[]);
  });
  final site = TenantSiteItem(
    id: 'site-1',
    name: 'Test Sitesi',
    city: 'İstanbul',
    address: 'Test Sokak 1',
    status: 'ACTIVE',
    planType: 'BASIC',
    totalUnits: 2,
    monthlyCollectionVolume: Decimal.zero,
    adminName: 'Yönetici',
    adminEmail: 'manager@example.com',
    adminPhone: '+90 532 000 00 00',
  );
  final controller =
      DashboardController(startAuthenticated: true, isTestMode: false)
        ..authSessionStore.userSession = UserSession(
          id: 'manager-1',
          fullName: 'Yönetici',
          email: 'manager@example.com',
          phone: '555-0100',
          role: UserRole.siteManager,
          siteName: 'Test Sitesi',
          unitName: '',
          authProvider: AuthProvider.local,
          permissions: PermissionScope.granted([
            'SITE_MANAGE',
            'PAYMENT_RECORD_MANUAL',
          ]),
        )
        ..setManagedSitesForTesting(site, [site]);
  addTearDown(() {
    controller.dispose();
    ApiClient.transport = previous;
  });
  return controller;
}

Future<void> _openFlatForm(
  WidgetTester tester,
  DashboardController controller,
) async {
  final flat = FlatPaymentStatus(
    id: 'u4',
    block: 'A Blok',
    unitNo: 4,
    residentName: 'Kaya',
    amountDue: Decimal.parse('1522.50'),
    daysOverdue: 0,
    isPaid: false,
    openDebtsByRole: {'OWNER': Decimal.parse('1522.50')},
    openDebtorNames: const ['Kaya'],
    openDebtors: [
      OpenFlatDebtor(
        debtorType: 'OWNER',
        personId: 4,
        name: 'Kaya',
        amount: Decimal.parse('1522.50'),
        dueIds: const ['due-1'],
      ),
    ],
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                openFlatCollection(context, controller, flat, () {}),
            child: const Text('Collect'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Collect'));
  await _preview(tester);
}

Future<void> _preview(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

String _amount(WidgetTester tester) => tester
    .widget<SpMoneyFormField>(find.byType(SpMoneyFormField))
    .controller!
    .text;

void main() {
  // covers: SC-07-05-03
  testWidgets('a flat collection above the open debt goes to advance', (
    tester,
  ) async {
    final previews = <Map<String, dynamic>>[];
    await _openFlatForm(tester, _controller(tester, previews));
    expect(previews.last['designation']['due_ids'], ['due-1']);

    await tester.enterText(find.byType(SpMoneyFormField), '9000,00');
    await _preview(tester);

    expect(previews.last['designation'], isNull);
    expect(find.text('Avansa aktarılacak: ₺7.477,50'), findsOneWidget);
    expect(find.textContaining('genel tahsilat kullanın'), findsNothing);
  });

  // covers: SC-07-05-05
  testWidgets('the prefilled amount follows the collection date', (
    tester,
  ) async {
    final previews = <Map<String, dynamic>>[];
    await _openFlatForm(
      tester,
      _controller(tester, previews, owedOnEarlierDate: '1500.00'),
    );
    expect(_amount(tester), '1.522,50');

    tester
        .widget<SpEffectiveDateField>(find.byType(SpEffectiveDateField))
        .onChanged(DateTime(2026, 11, 1));
    await _preview(tester);
    await _preview(tester); // the lowered amount previews again

    expect(_amount(tester), '1.500,00');
    expect(find.textContaining('genel tahsilat kullanın'), findsNothing);
  });

  // covers: SC-07-05-04
  testWidgets('cash can be taken as advance for a flat with no open debt', (
    tester,
  ) async {
    final previews = <Map<String, dynamic>>[];
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _controller(tester, previews);
    await tester.pumpWidget(
      MaterialApp(
        // The square test font overflows the menu rows at full size.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesManagementView(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Diğer Kasa İşlemleri'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Nakit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('payment_manual_unit')));
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:4').hitTestable(), findsOneWidget);
  });
}
