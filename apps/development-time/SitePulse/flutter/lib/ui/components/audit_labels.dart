import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

/// Every user-facing string of the audit list lives in this file so the page
/// can be translated in one pass. The Turkish wording, the relative-time
/// suffixes and the locale-aware date format are tracked in #1285.

/// Readable labels for the event-catalog actions (architecture report 6.5) and
/// the access events the page already knows. Keys are the stable server codes.
const Map<String, String> auditActionLabels = {
  'AUTH_LOGIN_SUCCEEDED': 'Signed in',
  'AUTH_LOGIN_FAILED': 'Sign-in failed',
  'AUTH_SESSION_REVOKED': 'Session ended',
  'AUTH_PASSWORD_CHANGED': 'Password changed',
  'AUTH_PASSWORD_RESET_BY_ADMIN': 'Password reset by administrator',
  'AUTHZ_DENIED': 'Access denied',
  'REGISTRATION_APPROVED': 'Registration approved',
  'REGISTRATION_REJECTED': 'Registration rejected',
  'ROLE_GRANTED': 'Role granted',
  'ROLE_REVOKED': 'Role revoked',
  'HOUSEHOLD_MEMBER_ADDED': 'Household member added',
  'HOUSEHOLD_MEMBER_REMOVED': 'Household member removed',
  'UNIT_OWNERSHIP_TRANSFERRED': 'Unit ownership transferred',
  'UNIT_MOVE_IN': 'Move-in recorded',
  'UNIT_MOVE_OUT': 'Move-out recorded',
  'PAYMENT_RECORDED_MANUAL': 'Payment recorded manually',
  'PAYMENT_RECORDED': 'Payment recorded',
  'PAYMENT_CREATED': 'Payment created',
  'PAYMENT_REVERSED': 'Payment reversed',
  'LEDGER_TRANSFER': 'Ledger transfer',
  'RECONCILIATION_CONFIRMED': 'Bank match confirmed',
  'BANK_ACCOUNT_CHANGED': 'Bank account changed',
  'BANK_INTEGRATION_CONFIGURED': 'Bank integration configured',
  'SITE_CREATED': 'Site created',
  'SITE_SUSPENDED': 'Site suspended',
  'SUBSCRIPTION_CHANGED': 'Subscription changed',
  'SUPPORT_GRANT_CREATED': 'Support access granted',
  'SUPPORT_GRANT_USED': 'Support access used',
  'SUPPORT_GRANT_REVOKED': 'Support access revoked',
  'AUDIT_LOG_READ': 'Audit log viewed',
  'AUDIT_LOG_EXPORTED': 'Audit log exported',
};

/// Past-tense wording for the `table.OPERATION` secondary actions.
const Map<String, String> auditOperationLabels = {
  'INSERT': 'created',
  'CREATE': 'created',
  'UPDATE': 'updated',
  'DELETE': 'deleted',
};

const String auditActorSystem = 'System';
const String auditActorUnknown = 'Unknown user';
const String auditTimeUnknown = 'Time unknown';
const String auditResourceNone = 'No resource';
const String auditOutcomePrefix = 'Outcome';

String _sentence(String words) {
  final cleaned = words
      .split(RegExp(r'[_\s]+'))
      .where((w) => w.isNotEmpty)
      .join(' ')
      .toLowerCase();
  if (cleaned.isEmpty) return cleaned;
  return cleaned[0].toUpperCase() + cleaned.substring(1);
}

/// Human label for an action code; unknown codes get a readable fallback.
String auditActionLabel(String action) {
  final code = action.trim();
  if (code.isEmpty) return 'Unknown action';
  final known = auditActionLabels[code.toUpperCase()];
  if (known != null) return known;
  final dot = code.indexOf('.');
  if (dot > 0 && dot < code.length - 1) {
    final table = _sentence(code.substring(0, dot));
    final op = code.substring(dot + 1).toUpperCase();
    final verb = auditOperationLabels[op] ?? _sentence(op).toLowerCase();
    return '$table $verb';
  }
  return _sentence(code);
}

/// Readable relative time for recent events, absolute date and time otherwise.
String auditTimeLabel(DateTime? at, {DateTime? now}) {
  if (at == null) return auditTimeUnknown;
  final reference = (now ?? DateTime.now()).toUtc();
  final diff = reference.difference(at.toUtc());
  if (diff.isNegative || diff < const Duration(minutes: 1)) return 'Just now';
  if (diff < const Duration(hours: 1)) return '${diff.inMinutes} min ago';
  if (diff < const Duration(hours: 24)) return '${diff.inHours} h ago';
  return DateFormat('d MMM yyyy, HH:mm').format(at.toLocal());
}

/// Server-resolved actor name; never a raw id or email.
String auditActorLabel(AuditEvent event) {
  final name = event.actorName?.trim();
  if (name != null && name.isNotEmpty) return name;
  if (event.actorKind.toUpperCase() == 'SERVICE') return auditActorSystem;
  return auditActorUnknown;
}

/// Resource type in words plus the resource id when the server sent one.
String auditResourceLabel(AuditEvent event) {
  if (event.resourceType.isEmpty) return auditResourceNone;
  final type = _sentence(event.resourceType);
  final id = event.resourceId;
  return id == null ? type : '$type #$id';
}

/// Outcome wording; unknown server values keep their raw text.
String auditOutcomeLabel(AuditEvent event) => switch (event.outcome) {
  AuditOutcome.success => 'Succeeded',
  AuditOutcome.denied => 'Denied',
  AuditOutcome.failure => 'Failed',
  AuditOutcome.unknown => event.rawOutcome ?? 'Unknown',
};

const String auditSupportGrantBadge = 'Support access';
const String auditDetailTitle = 'Event details';
const String auditDetailChangesHeading = 'Changes';
const String auditDetailNoChanges = 'No field changes recorded for this event.';
const String auditDetailBefore = 'Before';
const String auditDetailAfter = 'After';
const String auditDetailEmptyValue = 'empty';
const String auditDetailRoleLabel = 'Role';
const String auditDetailSupportGrantLabel = 'Support grant';
const String auditDetailRequestIdLabel = 'Request ID';
const String auditDetailRequestIdNone = 'Not recorded';
const String auditDetailCopyRequestId = 'Copy request ID';
const String auditDetailRequestIdCopied = 'Request ID copied';
const String auditDetailCopyFailed =
    'Could not copy. Please select and copy the text manually.';
const String auditDetailTimeLabel = 'Time';
const String auditDetailActorLabel = 'Actor';
const String auditDetailResourceLabel = 'Resource';
const String auditDetailOutcomeLabel = 'Outcome';

/// One field-level change. [hasBefore] is false when the server only sent a
/// single value, so the sheet shows it as the new value without a "before".
class AuditFieldChange {
  final String field;
  final Object? before;
  final Object? after;
  final bool hasBefore;
  const AuditFieldChange(
    this.field,
    this.before,
    this.after, {
    this.hasBefore = true,
  });
}

const _beforeKeys = ['before', 'old', 'from', 'previous'];
const _afterKeys = ['after', 'new', 'to', 'current'];

String? _firstKey(Map<dynamic, dynamic> m, List<String> keys) {
  for (final k in keys) {
    if (m.containsKey(k)) return k;
  }
  return null;
}

/// Turns the free-form `changes` object into field rows. Tolerates
/// `{field: {before, after}}`, top-level `{before: {...}, after: {...}}` and
/// plain `{field: value}`; a non-map input yields no rows.
List<AuditFieldChange> auditFieldChanges(Object? changes) {
  if (changes is! Map || changes.isEmpty) return const [];
  final bKey = _firstKey(changes, _beforeKeys);
  final aKey = _firstKey(changes, _afterKeys);
  if (bKey != null &&
      aKey != null &&
      changes[bKey] is Map &&
      changes[aKey] is Map) {
    final before = changes[bKey] as Map;
    final after = changes[aKey] as Map;
    final fields = <String>{
      ...before.keys.map((k) => '$k'),
      ...after.keys.map((k) => '$k'),
    };
    return [for (final f in fields) AuditFieldChange(f, before[f], after[f])];
  }
  final rows = <AuditFieldChange>[];
  changes.forEach((key, value) {
    if (value is Map) {
      final b = _firstKey(value, _beforeKeys);
      final a = _firstKey(value, _afterKeys);
      // Only a diff when every key is a before/after key, so a nested object
      // that merely contains e.g. `current` stays a plain value.
      final onlyDiffKeys = value.keys.every(
        (k) => _beforeKeys.contains(k) || _afterKeys.contains(k),
      );
      if ((b != null || a != null) && onlyDiffKeys) {
        rows.add(
          AuditFieldChange(
            '$key',
            b == null ? null : value[b],
            a == null ? null : value[a],
          ),
        );
        return;
      }
    }
    rows.add(AuditFieldChange('$key', null, value, hasBefore: false));
  });
  return rows;
}

/// Display text for a changed value; null and empty show a placeholder.
String auditValueText(Object? value) {
  if (value == null) return auditDetailEmptyValue;
  if (value is String) return value.isEmpty ? auditDetailEmptyValue : value;
  if (value is Map || value is List) return jsonEncode(value);
  return '$value';
}
