@Tags(['finance'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/payments_phase3_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';

void main() {
  const pdfBytes = [0x25, 0x50, 0x44, 0x46];

  // covers: SC-07-15-08
  test('downloads the latest closing pack without a version query', () async {
    final transport = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/dues/periods/period-1/closing-pack');
      expect(request.url.hasQuery, isFalse);
      return http.Response.bytes(pdfBytes, 200);
    });
    addTearDown(transport.close);
    final datasource = PaymentsPhase3RemoteDatasource(
      client: SitePulseApiClient(transport: transport),
    );

    expect(await datasource.closingPackPdf('period-1', null), pdfBytes);
  });

  test('downloads an explicitly selected closing pack version', () async {
    final transport = MockClient((request) async {
      expect(request.url.queryParameters, {'version': '2'});
      return http.Response.bytes(pdfBytes, 200);
    });
    addTearDown(transport.close);
    final datasource = PaymentsPhase3RemoteDatasource(
      client: SitePulseApiClient(transport: transport),
    );

    expect(await datasource.closingPackPdf('period-1', 2), pdfBytes);
  });
}
