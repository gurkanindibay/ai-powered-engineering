/// Server-side filters for the tenant audit trail.
///
/// A date range is always a complete, bounded pair ([from] inclusive, [to]
/// exclusive); the server rejects half-open or over-long ranges.
class AuditEventFilter {
  final DateTime? from;
  final DateTime? to;
  final String? actionCategory;
  final String? actor;
  final String? outcome;
  final String? resourceType;
  final String? resourceId;
  final String? siteId;

  const AuditEventFilter({
    this.from,
    this.to,
    this.actionCategory,
    this.actor,
    this.outcome,
    this.resourceType,
    this.resourceId,
    this.siteId,
  });

  /// True when no filter is set.
  bool get isEmpty =>
      from == null &&
      to == null &&
      actionCategory == null &&
      actor == null &&
      outcome == null &&
      resourceType == null &&
      resourceId == null &&
      siteId == null;

  /// Number of active filter groups (the date range counts once).
  int get activeCount => [
    from != null && to != null,
    actionCategory != null,
    actor != null,
    outcome != null,
    resourceType != null,
    resourceId != null,
    siteId != null,
  ].where((active) => active).length;

  /// Query parameters for `/api/v1/audit/events` and `/api/v1/audit/export`.
  Map<String, String> toQueryParameters() => {
    if (from != null && to != null) ...{
      'from': from!.toUtc().toIso8601String(),
      'to': to!.toUtc().toIso8601String(),
    },
    'action_category': ?actionCategory,
    'actor': ?actor,
    'outcome': ?outcome,
    'resource_type': ?resourceType,
    'resource_id': ?resourceId,
    'scope_site_id': ?siteId,
  };

  @override
  bool operator ==(Object other) =>
      other is AuditEventFilter &&
      other.from == from &&
      other.to == to &&
      other.actionCategory == actionCategory &&
      other.actor == actor &&
      other.outcome == outcome &&
      other.resourceType == resourceType &&
      other.resourceId == resourceId &&
      other.siteId == siteId;

  @override
  int get hashCode => Object.hash(
    from,
    to,
    actionCategory,
    actor,
    outcome,
    resourceType,
    resourceId,
    siteId,
  );
}
