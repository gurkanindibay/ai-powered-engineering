@Tags(['finance'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

const _managerLogin = {
  'access_token': 'test-token',
  'refresh_token': 'test-refresh',
  'token_type': 'Bearer',
  'expires_in': 900,
  'user': {
    'id': '7',
    'email': 'm@sitepulse.test',
    'full_name': 'Manager',
    'phone': '',
    'role': 'SITE_MANAGER',
    'site_id': '1',
    'unit_id': '',
    'auth_provider': 'LOCAL',
    'must_change_password': false,
    'permissions': <String>[],
  },
};

void main() {
  // covers: SC-09-10-23
  test('an approved bank match reloads the payment figures', () async {
    final previous = ApiClient.transport;
    final requested = <String>[];
    ApiClient.clearSession();
    ApiClient.transport = MockClient((request) async {
      final path = request.url.path;
      requested.add(path);
      if (path.endsWith('confirm-reconciliation'))
        return http.Response('', 204);
      if (path == '/api/v1/auth/login') {
        return http.Response(jsonEncode(_managerLogin), 200);
      }
      return http.Response(path.endsWith('/overview') ? '{}' : '[]', 200);
    });
    final controller = DashboardController();
    addTearDown(() {
      controller.dispose();
      ApiClient.clearSession();
      ApiClient.transport = previous;
    });
    await pumpEventQueue();
    expect(
      await controller.loginWithPassword('m@sitepulse.test', 'test-only-pass'),
      isTrue,
    );
    await pumpEventQueue();

    expect(await controller.confirmReconciliation(['match-1']), isTrue);

    // The period summaries come from the site overview, reloaded afterwards.
    final confirmed = requested.indexWhere(
      (path) => path.endsWith('confirm-reconciliation'),
    );
    expect(confirmed, isNonNegative);
    expect(
      requested.skip(confirmed + 1),
      contains('/api/v1/site-admin/overview'),
    );
  });
}
