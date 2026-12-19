import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';

import '../datasources/auth_security_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [AuthSecurityRepository] backed by [AuthSecurityRemoteDatasource].
class ApiAuthSecurityRepository implements AuthSecurityRepository {
  final AuthSecurityRemoteDatasource _datasource;

  ApiAuthSecurityRepository({
    SitePulseApiClient? client,
    AuthSecurityRemoteDatasource? datasource,
  }) : _datasource = datasource ?? AuthSecurityRemoteDatasource(client: client);

  @override
  Future<void> activateAccount({
    required String token,
    required String newPassword,
  }) => _datasource.activateAccount(token: token, newPassword: newPassword);

  @override
  Future<void> requestPasswordReset({required String email}) =>
      _datasource.requestPasswordReset(email: email);

  @override
  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) => _datasource.resetPassword(token: token, newPassword: newPassword);

  @override
  Future<void> confirmEmail({required String token}) =>
      _datasource.confirmEmail(token: token);

  @override
  Future<bool> restoreSession() => _datasource.restoreSession();

  @override
  Future<bool> verifyStepUpPassword(String password) =>
      _datasource.verifyStepUpPassword(password);

  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    bool export = false,
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) => _datasource.fetchAuditEvents(
    export: export,
    beforeEventId: beforeEventId,
    limit: limit,
    includeAccessEvents: includeAccessEvents,
    filter: filter,
  );

  @override
  Future<AuditExportFile?> exportAuditEvents({
    AuditEventFilter filter = const AuditEventFilter(),
  }) => _datasource.exportAuditEvents(filter: filter);
}
