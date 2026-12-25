@Tags(['finance'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  // covers: SC-09-10-23
  test('an approved bank match reloads the payment figures', () async {
    final previous = ApiClient.transport;
    ApiClient.transport = MockClient(
      (request) async => request.url.path.endsWith('confirm-reconciliation')
          ? http.Response('', 204)
          : http.Response('[]', 200),
    );
    final controller = DashboardController(isTestMode: false);
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previous;
    });
    var reloads = 0;
    controller.paymentsController.addListener(() => reloads++);

    expect(await controller.confirmReconciliation(['match-1']), isTrue);

    // The dues period summaries listen to the payments controller.
    expect(reloads, greaterThan(0));
  });
}
