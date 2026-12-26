import 'dart:convert';

import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'sitepulse_api_client.dart';

/// HTTP adapter for capital-project endpoints.
class CapitalProjectsRemoteDatasource {
  final SitePulseApiClient _client;

  CapitalProjectsRemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _base = '/api/v1/capital-projects';
  static const _timeout = Duration(seconds: 8);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  Future<List<CapitalProjectItem>> projects({String? siteId}) async {
    final response = await _client
        .get(_client.uri(_base, {'site_id': ?siteId}))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(CapitalProjectItem.fromJson)
        .toList();
  }

  Future<CapitalProjectItem> project(String projectId) async {
    final response = await _client
        .get(_client.uri('$_base/$projectId'))
        .timeout(_timeout);
    return CapitalProjectItem.fromJson(_client.decodeMap(response));
  }

  Future<List<CapitalProjectInstallmentItem>> installments(
    String projectId,
  ) async {
    final response = await _client
        .get(_client.uri('$_base/$projectId/installments'))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(CapitalProjectInstallmentItem.fromJson)
        .toList();
  }

  Future<List<CapitalContractorDisbursementItem>> disbursements(
    String projectId,
  ) async {
    final response = await _client
        .get(_client.uri('$_base/$projectId/disbursements'))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(CapitalContractorDisbursementItem.fromJson)
        .toList();
  }

  Future<List<UnitCapitalShareItem>> unitShares(String projectId) async {
    final response = await _client
        .get(_client.uri('$_base/$projectId/unit-shares'))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(UnitCapitalShareItem.fromJson)
        .toList();
  }

  Future<List<int>> auditExportCsv(String projectId) async {
    final response = await _client
        .get(_client.uri('$_base/$projectId/audit-export', {'format': 'csv'}))
        .timeout(_timeout);
    // decodeMap raises the API error for non-success statuses.
    if (response.statusCode != 200) _client.decodeMap(response);
    return response.bodyBytes;
  }

  Future<CapitalProjectItem> createProject(CapitalProjectDraft draft) async {
    final response = await _client
        .post(
          _client.uri(_base),
          headers: _jsonHeaders,
          body: jsonEncode(draft.toJson()),
        )
        .timeout(_timeout);
    return CapitalProjectItem.fromJson(_client.decodeMap(response));
  }

  Future<CapitalProjectItem> updateProject(
    String projectId,
    CapitalProjectDraft draft, {
    String? decisionReference,
  }) async {
    final response = await _client
        .put(
          _client.uri('$_base/$projectId'),
          headers: _jsonHeaders,
          body: jsonEncode({
            ...draft.toJson(),
            'decision_reference': ?decisionReference,
          }),
        )
        .timeout(_timeout);
    return CapitalProjectItem.fromJson(_client.decodeMap(response));
  }

  Future<CapitalProjectItem> cancelProject(
    String projectId,
    String reason,
  ) async {
    final response = await _client
        .post(
          _client.uri('$_base/$projectId/cancel'),
          headers: _jsonHeaders,
          body: jsonEncode({'reason': reason}),
        )
        .timeout(_timeout);
    return CapitalProjectItem.fromJson(_client.decodeMap(response));
  }

  Future<Map<String, dynamic>> accrueInstallment(
    String projectId,
    int installmentNumber,
  ) async {
    final response = await _client
        .post(
          _client.uri('$_base/$projectId/accrue-installment'),
          headers: _jsonHeaders,
          body: jsonEncode({'installment_number': installmentNumber}),
        )
        .timeout(_timeout);
    return _client.decodeMap(response);
  }

  Future<CapitalContractorDisbursementItem> recordDisbursement(
    String projectId,
    CapitalDisbursementDraft draft,
  ) async {
    final response = await _client
        .post(
          _client.uri('$_base/$projectId/disbursements'),
          headers: _jsonHeaders,
          body: jsonEncode(draft.toJson()),
        )
        .timeout(_timeout);
    return CapitalContractorDisbursementItem.fromJson(
      _client.decodeMap(response),
    );
  }
}
