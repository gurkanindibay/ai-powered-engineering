import 'dart:convert';

import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

import '../datasources/sitepulse_api_client.dart';

class ApiOpeningBalanceRepository implements OpeningBalanceRepository {
  final SitePulseApiClient _client;

  ApiOpeningBalanceRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _path = '/api/v1/accounting/opening-balances';
  static const _timeout = Duration(seconds: 15);
  static const _headers = {'Content-Type': 'application/json'};

  @override
  Future<OpeningBalances> load() async {
    final response = await _client.get(_client.uri(_path)).timeout(_timeout);
    return OpeningBalances.fromJson(_client.decodeMap(response));
  }

  @override
  Future<OpeningBalances> saveDraft(OpeningDraft draft) async {
    final response = await _client
        .put(
          _client.uri(_path),
          headers: _headers,
          body: json.encode(draft.toJson()),
        )
        .timeout(_timeout);
    return OpeningBalances.fromJson(_client.decodeMap(response));
  }

  @override
  Future<OpeningBalances> correct(OpeningCorrectionRequest request) async {
    final response = await _client
        .post(
          _client.uri('$_path/corrections'),
          headers: _headers,
          body: json.encode(request.toJson()),
        )
        .timeout(_timeout);
    return OpeningBalances.fromJson(_client.decodeMap(response));
  }

  @override
  Future<OpeningBalances> confirm() async {
    final response = await _client
        .post(_client.uri('$_path/confirm'), headers: _headers, body: '{}')
        .timeout(_timeout);
    return OpeningBalances.fromJson(_client.decodeMap(response));
  }
}
