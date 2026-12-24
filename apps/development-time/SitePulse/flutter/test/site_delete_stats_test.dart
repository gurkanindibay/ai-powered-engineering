import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  test('deleting a site re-fetches the platform stats', () async {
    final requests = <String>[];
    ApiClient.transport = MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      final body = request.method == 'GET' && request.url.path.endsWith('/sites')
          ? '[{"site_id":"14","site_name":"Example Site","total_units":0}]'
          : '{}';
      return http.Response(body, 200, request: request);
    });
    final controller = DashboardController();
    addTearDown(controller.dispose);
    await controller.fetchSaasSites();
    await pumpEventQueue();
    requests.clear();

    expect(controller.deleteSite('14'), isTrue);
    await pumpEventQueue();

    final deleted = requests.indexOf('DELETE /api/v1/saas/sites/14');
    expect(deleted, isNonNegative);
    expect(requests.indexOf('GET /api/v1/saas/stats'), greaterThan(deleted));
  });
}
