/// Outcome of an audited action. Unrecognised server values map to [unknown].
enum AuditOutcome {
  success,
  denied,
  failure,
  unknown;

  /// Maps a wire value (case-insensitive) to an outcome, never throwing.
  static AuditOutcome parse(Object? raw) {
    if (raw is! String) return AuditOutcome.unknown;
    return switch (raw.trim().toUpperCase()) {
      'SUCCESS' => AuditOutcome.success,
      'DENIED' => AuditOutcome.denied,
      'FAILURE' => AuditOutcome.failure,
      _ => AuditOutcome.unknown,
    };
  }
}

/// A single row of the tenant-scoped audit log.
class AuditEvent {
  final int eventId;
  final DateTime? occurredAt;
  final String actorKind;
  final String? actorId;
  final String? actorName;
  final String? role;
  final String action;
  final String resourceType;
  final String? resourceId;

  /// Server-resolved name of the resource (e.g. the dues period), if any.
  final String? resourceName;
  final AuditOutcome outcome;

  /// Raw server outcome string, kept for display when [outcome] is unknown.
  final String? rawOutcome;
  final String? supportGrantId;
  final String? requestId;

  /// Site the event belongs to, when it is site scoped.
  final String? siteId;
  final String? siteName;
  final bool siteDeleted;
  final Map<String, dynamic> changes;

  /// Unmodified server row, used for export so no fields are dropped.
  final Map<String, dynamic> raw;

  const AuditEvent({
    required this.eventId,
    this.occurredAt,
    this.actorKind = '',
    this.actorId,
    this.actorName,
    this.role,
    this.action = '',
    this.resourceType = '',
    this.resourceId,
    this.resourceName,
    this.outcome = AuditOutcome.unknown,
    this.rawOutcome,
    this.supportGrantId,
    this.requestId,
    this.siteId,
    this.siteName,
    this.siteDeleted = false,
    this.changes = const {},
    this.raw = const {},
  });

  /// Defensive parser: tolerates missing optional fields and wrong types.
  /// Returns null when the row has no usable event id.
  static AuditEvent? tryParse(Object? row) {
    if (row is! Map) return null;
    final id = _int(row['event_id']);
    if (id == null) return null;
    final rawChanges = row['changes'];
    return AuditEvent(
      eventId: id,
      occurredAt: _date(row['occurred_at']),
      actorKind: _str(row['actor_kind']) ?? '',
      actorId: _str(row['actor_id']),
      actorName: _str(row['actor_name']),
      role: _str(row['actor_role']) ?? _str(row['role']),
      action: _str(row['action']) ?? '',
      resourceType: _str(row['resource_type']) ?? '',
      resourceId: _str(row['resource_id']),
      resourceName: _str(row['resource_name']),
      outcome: AuditOutcome.parse(row['outcome']),
      rawOutcome: _str(row['outcome']),
      supportGrantId: _str(row['support_grant_id']),
      requestId: _str(row['request_id']),
      siteId: _str(row['scope_site_id']) ?? _str(row['site_id']),
      siteName: _str(row['site_name']),
      siteDeleted: row['site_deleted'] == true,
      changes: rawChanges is Map
          ? Map<String, dynamic>.from(rawChanges)
          : const {},
      raw: Map<String, dynamic>.from(row),
    );
  }

  /// Original server row when parsed from the wire, otherwise a rebuilt map.
  Map<String, dynamic> toJson() => raw.isNotEmpty ? Map.of(raw) : _rebuild();

  /// Server timestamp text exactly as received, for display.
  String get occurredAtText =>
      _str(raw['occurred_at']) ?? occurredAt?.toIso8601String() ?? '';

  Map<String, dynamic> _rebuild() => {
    'event_id': eventId,
    'occurred_at': occurredAt?.toIso8601String(),
    'actor_kind': actorKind,
    'actor_id': actorId,
    'actor_name': actorName,
    'actor_role': role,
    'action': action,
    'resource_type': resourceType,
    'resource_id': resourceId,
    'resource_name': resourceName,
    'outcome': rawOutcome ?? outcome.name.toUpperCase(),
    'support_grant_id': supportGrantId,
    'request_id': requestId,
    'scope_site_id': siteId,
    'site_name': siteName,
    'changes': changes,
  };

  static String? _str(Object? v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static int? _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;
}
