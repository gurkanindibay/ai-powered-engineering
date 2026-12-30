@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/payments_phase3_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';

void main() {
  test('selected debts are sent as an exact designation', () async {
    late Map<String, dynamic> body;
    final client = SitePulseApiClient(
      baseUrlOverride: 'https://sitepulse.test',
      transport: MockClient((request) async {
        expect(request.url.path, '/api/v1/residents/2/payment-intents');
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'id': '1', 'amount': '1600.00', 'status': 'CREATED'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await PaymentsPhase3RemoteDatasource(client: client)
        .payDesignated('2', Decimal.parse('1600.00'), ['42']);
    expect(body['designation'], {
      'due_ids': ['42'],
      'exact': true,
    });
  });
}
