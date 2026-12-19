import '../models/audit_event.dart';
import '../models/audit_event_filter.dart';
import '../models/audit_export_file.dart';

/// Repository contract for account activation, email confirmation, step-up
/// password verification, and tenant-scoped audit log queries.
abstract interface class AuthSecurityRepository {
  Future<void> activateAccount({
    required String token,
    required String newPassword,
  });

  Future<void> requestPasswordReset({required String email});

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  });

  Future<void> confirmEmail({required String token});

  Future<bool> restoreSession();

  Future<bool> verifyStepUpPassword(String password);

  Future<List<AuditEvent>> fetchAuditEvents({
    bool export = false,
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  });

  /// Generates the CSV export for [filter] on the server. Returns `null` when
  /// the server asks for a recent password check (`STEP_UP_REQUIRED`); any other
  /// failure is thrown.
  Future<AuditExportFile?> exportAuditEvents({
    AuditEventFilter filter = const AuditEventFilter(),
  });
}
