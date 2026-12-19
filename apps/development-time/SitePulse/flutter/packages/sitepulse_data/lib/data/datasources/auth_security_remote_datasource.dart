import 'dart:convert';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';

import '../../logging/app_logger.dart';
import 'sitepulse_api_client.dart';

/// Remote datasource for account activation/confirmation links, step-up password
/// checks, and tenant-scoped audit logs.
class AuthSecurityRemoteDatasource {
  final SitePulseApiClient _client;

  AuthSecurityRemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 15);
  static const _json = {'Content-Type': 'application/json'};

  Future<void> activateAccount({
    required String token,
    required String newPassword,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/activate'),
          headers: _json,
          body: json.encode({'token': token, 'new_password': newPassword}),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  Future<void> requestPasswordReset({required String email}) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/forgot-password'),
          headers: _json,
          body: json.encode({'email': email}),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/reset-password'),
          headers: _json,
          body: json.encode({'token': token, 'new_password': newPassword}),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  Future<void> confirmEmail({required String token}) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/confirm-email'),
          headers: _json,
          body: json.encode({'token': token}),
        )
        .timeout(_timeout);
    _client.decode(response);
  }

  Future<bool> restoreSession() => _client.restoreSessionFromCookie();

  /// Returns `true` when the password is verified and `false` only when the
  /// server rejects it as wrong (403). Every other failure (401 expired session,
  /// 429 rate limit, 5xx, timeout) is thrown so callers can tell it apart from a
  /// wrong password.
  Future<bool> verifyStepUpPassword(String password) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/auth/step-up'),
          headers: _json,
          body: jsonEncode({'password': password}),
        )
        .timeout(_timeout);
    if (response.statusCode == 200) return true;
    if (response.statusCode == 403) return false;
    throw ApiException(
      message: 'Step-up verification failed.',
      statusCode: response.statusCode,
    );
  }

  Future<AuditExportFile?> exportAuditEvents({
    AuditEventFilter filter = const AuditEventFilter(),
  }) async {
    final result = await _client
        .get(
          _client.uri('/api/v1/audit/export', {
            'format': 'csv',
            ...filter.toQueryParameters(),
          }),
        )
        .timeout(_timeout);
    if (result.statusCode == 403 && _isStepUpRequired(result.body)) {
      return null;
    }
    if (result.statusCode != 200) {
      throw ApiException(
        message: 'Audit export is unavailable or not permitted.',
        statusCode: result.statusCode,
      );
    }
    final disposition = result.headers['content-disposition'] ?? '';
    final name = RegExp(r'filename="([^"]+)"')
        .firstMatch(disposition)
        ?.group(1);
    return AuditExportFile(
      filename: name ?? 'audit-export.csv',
      mimeType: 'text/csv',
      content: utf8.decode(result.bodyBytes),
    );
  }

  static bool _isStepUpRequired(String body) {
    try {
      final data = jsonDecode(body);
      final error = data is Map ? data['error'] : null;
      return error is Map && error['code'] == 'STEP_UP_REQUIRED';
    } catch (_) {
      return false;
    }
  }

  Future<List<AuditEvent>> fetchAuditEvents({
    bool export = false,
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) async {
    final result = await _client
        .get(
          _client.uri(
            export ? '/api/v1/audit/export' : '/api/v1/audit/events',
            {
              'limit': '$limit',
              ...filter.toQueryParameters(),
              if (!export && includeAccessEvents)
                'include_access_events': 'true',
              if (!export && beforeEventId != null) 'before': '$beforeEventId',
            },
          ),
        )
        .timeout(_timeout);
    if (result.statusCode != 200) {
      throw ApiException(
        message: 'Audit access is unavailable or not permitted.',
        statusCode: result.statusCode,
      );
    }
    final data = jsonDecode(result.body);
    final rows = data is Map ? data['events'] : null;
    if (rows is! List) {
      AppLogger.warn('Audit response has no events list', tag: 'Audit');
      return const [];
    }
    final events = rows
        .map(AuditEvent.tryParse)
        .whereType<AuditEvent>()
        .toList();
    final skipped = rows.length - events.length;
    if (skipped > 0) {
      AppLogger.warn('Skipped malformed audit rows: $skipped', tag: 'Audit');
    }
    return events;
  }
}
