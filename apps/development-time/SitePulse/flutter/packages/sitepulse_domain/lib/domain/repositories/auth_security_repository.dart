import '../models/audit_event.dart';
import '../models/audit_event_filter.dart';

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
}
