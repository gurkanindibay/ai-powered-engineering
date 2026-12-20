import 'dart:convert';

import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';

import 'sitepulse_api_client.dart';

/// Remote datasource for site-level proration policy and recurring accrual
/// schedule endpoints (`STORY-07-09` / `STORY-07-10`).
class AccrualSettingsRemoteDatasource {
  final SitePulseApiClient _client;

  AccrualSettingsRemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 15);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  Map<String, String>? _siteQuery(String? siteId) =>
      siteId == null || siteId.isEmpty ? null : {'site_id': siteId};

  Future<bool> prorationPolicy({String? siteId}) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/proration-policy', _siteQuery(siteId)))
        .timeout(_timeout);
    final map = _client.decodeMap(response);
    return map['proration_enabled'] as bool? ?? false;
  }

  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/site-admin/proration-policy', _siteQuery(siteId)),
          headers: _jsonHeaders,
          body: json.encode({'proration_enabled': enabled}),
        )
        .timeout(_timeout);
    final map = _client.decodeMap(response);
    return map['proration_enabled'] as bool? ?? false;
  }

  Future<AccrualSchedule> accrualSchedule() async {
    final response = await _client
        .get(_client.uri('/api/v1/accrual-schedule'))
        .timeout(_timeout);
    return AccrualSchedule.fromJson(_client.decodeMap(response));
  }

  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule schedule) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/accrual-schedule'),
          headers: _jsonHeaders,
          body: json.encode(schedule.toJson()),
        )
        .timeout(_timeout);
    return AccrualSchedule.fromJson(_client.decodeMap(response));
  }
}
