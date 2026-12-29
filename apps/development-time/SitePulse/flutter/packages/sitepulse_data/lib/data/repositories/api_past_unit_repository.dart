import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';

import '../datasources/sitepulse_api_client.dart';

class ApiPastUnitRepository implements PastUnitRepository {
  final SitePulseApiClient _client;

  ApiPastUnitRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 10);

  @override
  Future<List<PastUnit>> pastUnits() async {
    final response = await _client
        .get(_client.uri('/api/v1/auth/past-units'))
        .timeout(_timeout);
    return (_client.decode(response) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(PastUnit.fromJson)
        .toList();
  }
}
