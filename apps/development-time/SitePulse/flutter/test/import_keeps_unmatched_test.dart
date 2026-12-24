@Tags(['finance', 'core'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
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
  // covers: SC-09-10-07
  test('an import reloads earlier unmatched rows from the server queue', () async {
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/reconciliation-queue')) {
        return http.Response(
          jsonEncode([
            {
              'match_id': 'EARLIER-1',
              'status_code': 'ESLESTIRILEMEDI',
              'transaction': {
                'transaction_id': 'T-1',
                'date': '2026-11-01',
                'amount': '1250.00',
                'description': 'Earlier transfer',
              },
            },
          ]),
          200,
          request: request,
        );
      }
      return http.Response('{}', 404, request: request);
    });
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

    await controller.fetchReconciliationQueue('site-1');
    controller.parseBankStatement(
      '01.11.2026;TXN99;Bilinmeyen;1.320,00;TL',
    );
    final result = await controller.stageImportedQueue();

    expect(result.imported, hasLength(1));
    expect(
      controller.unmatchedBankTransactions.map((item) => item.matchId),
      contains('EARLIER-1'),
    );
  });
}
