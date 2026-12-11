import 'dart:convert';

import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';

import '../../logging/app_logger.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [AccountantRepository] over the SitePulse API.
class ApiAccountantRepository implements AccountantRepository {
  ApiAccountantRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  final SitePulseApiClient _client;

  static const _timeout = Duration(seconds: 15);

  Future<List<Map<String, dynamic>>> _rows(
    String path, [
    Map<String, String>? query,
  ]) async {
    final response = await _client
        .get(_client.uri(path, query))
        .timeout(_timeout);
    return (_client.decode(response) as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  @override
  Future<List<AccountantBoardRow>> board() async =>
      (await _rows('/api/v1/accountant/board'))
          .map(AccountantBoardRow.fromJson)
          .toList();

  @override
  Future<void> openSite(String siteId) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/switch-site'),
          headers: const {'Content-Type': 'application/json'},
          body: json.encode({'site_id': siteId}),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => (await _rows(
    '/api/v1/dues/periods',
    siteId == null ? null : {'site_id': siteId},
  )).map(DuesPeriodItem.fromJson).toList();

  @override
  Future<void> reviewPeriod(
    String periodId,
    String status, {
    String? comment,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/dues/periods/$periodId/review'),
          headers: const {'Content-Type': 'application/json'},
          body: json.encode({
            'status': status,
            if (comment != null) 'comment': comment,
          }),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  @override
  Future<DuesPeriodSummary?> periodSummary(String periodId) async {
    try {
      final response = await _client
          .get(_client.uri('/api/v1/dues/periods/$periodId/summary'))
          .timeout(_timeout);
      return DuesPeriodSummary.fromJson(
        _client.decode(response) as Map<String, dynamic>,
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period summary request failed',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}
