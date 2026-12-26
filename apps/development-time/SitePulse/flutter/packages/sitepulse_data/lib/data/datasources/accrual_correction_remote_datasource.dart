import 'dart:convert';

import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

import 'sitepulse_api_client.dart';

/// Remote datasource for accrual corrections (`STORY-07-11`) and closed-period
/// bulk tariff corrections (`EC-6`).
class AccrualCorrectionRemoteDatasource {
  final SitePulseApiClient _client;

  AccrualCorrectionRemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 15);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  Map<String, String>? _siteQuery(String? siteId) =>
      siteId == null || siteId.isEmpty ? null : {'site_id': siteId};

  Future<List<AccrualCorrection>> listCorrections() async {
    final response = await _client
        .get(_client.uri('/api/v1/accrual-corrections'))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(AccrualCorrection.fromJson)
        .toList();
  }

  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  ) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/accrual-corrections'),
          headers: _jsonHeaders,
          body: json.encode(input.toJson()),
        )
        .timeout(_timeout);
    return AccrualCorrection.fromJson(_client.decodeMap(response));
  }

  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  }) async {
    final trimmedNote = note?.trim();
    final response = await _client
        .post(
          _client.uri('/api/v1/accrual-corrections/$id/decide'),
          headers: _jsonHeaders,
          body: json.encode({
            'approve': approve,
            if (trimmedNote != null && trimmedNote.isNotEmpty)
              'note': trimmedNote,
          }),
        )
        .timeout(_timeout);
    return AccrualCorrection.fromJson(_client.decodeMap(response));
  }

  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) async {
    final encodedPeriod = Uri.encodeComponent(periodId);
    final response = await _client
        .post(
          _client.uri(
            '/api/v1/billing-periods/$encodedPeriod/bulk-tariff-correction',
          ),
          headers: _jsonHeaders,
          body: json.encode(input.toJson()),
        )
        .timeout(_timeout);
    return BulkTariffCorrectionResult.fromJson(_client.decodeMap(response));
  }

  Future<List<DuesPeriodItem>> billingPeriods({String? siteId}) async {
    final response = await _client
        .get(_client.uri('/api/v1/dues/periods', _siteQuery(siteId)))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(DuesPeriodItem.fromJson)
        .toList();
  }

  Future<List<HouseTypeTariff>> houseTypes({String? siteId}) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/house-types', _siteQuery(siteId)))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(HouseTypeTariff.fromJson)
        .toList();
  }

  Future<List<HomeOwnerItem>> units({String? siteId}) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/home-owners', _siteQuery(siteId)))
        .timeout(_timeout);
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(HomeOwnerItem.fromJson)
        .toList();
  }

  Future<ResidentStatement> unitStatement(String unitId) async {
    // Not the resident statement: the accountant may not read that (#1780).
    final response = await _client
        .get(
          _client.uri('/api/v1/accrual-corrections/debts', {'unit_id': unitId}),
        )
        .timeout(_timeout);
    return ResidentStatement.fromJson(_client.decodeMap(response));
  }
}
