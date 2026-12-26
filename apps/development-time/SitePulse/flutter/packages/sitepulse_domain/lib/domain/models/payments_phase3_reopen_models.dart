part of 'payments_phase3_models.dart';

/// A unit whose already-sent statement a reopen could change (RO-7).
class ReopenImpactUnit {
  final String unitId;
  final int unitNumber;

  const ReopenImpactUnit({required this.unitId, required this.unitNumber});

  factory ReopenImpactUnit.fromJson(Map<String, dynamic> json) =>
      ReopenImpactUnit(
        unitId: (json['unit_id'] ?? '').toString(),
        unitNumber: (json['unit_number'] as num?)?.toInt() ?? 0,
      );
}

/// A month a reopen request covers.
class ReopenImpactPeriod {
  final String periodId;
  final String periodKey;

  const ReopenImpactPeriod({required this.periodId, required this.periodKey});

  factory ReopenImpactPeriod.fromJson(Map<String, dynamic> json) =>
      ReopenImpactPeriod(
        periodId: (json['period_id'] ?? '').toString(),
        periodKey: (json['period_key'] ?? '').toString(),
      );
}

/// What a reopen would touch, from
/// `GET /api/v1/dues/periods/{id}/reopen-impact` (RO-7, RO-1). It only
/// informs: above [threshold] it warns and asks for a reason, never blocks.
class ReopenImpact {
  final String periodKey;
  final List<ReopenImpactPeriod> laterClosedPeriods;
  final List<ReopenImpactPeriod> coveredPeriods;
  final List<ReopenImpactUnit> affectedUnits;
  final int affectedUnitCount;
  final int threshold;
  final bool exceedsThreshold;
  final bool suggestAdjustment;

  const ReopenImpact({
    required this.periodKey,
    this.laterClosedPeriods = const [],
    this.coveredPeriods = const [],
    this.affectedUnits = const [],
    this.affectedUnitCount = 0,
    this.threshold = 10,
    this.exceedsThreshold = false,
    this.suggestAdjustment = false,
  });

  bool get hasLaterClosedPeriods => laterClosedPeriods.isNotEmpty;

  factory ReopenImpact.fromJson(Map<String, dynamic> json) {
    List<T> rows<T>(Object? raw, T Function(Map<String, dynamic>) parse) => [
      if (raw is List)
        for (final row in raw)
          if (row is Map<String, dynamic>) parse(row),
    ];
    return ReopenImpact(
      periodKey: (json['period_key'] ?? '').toString(),
      laterClosedPeriods: rows(
        json['later_closed_periods'],
        ReopenImpactPeriod.fromJson,
      ),
      coveredPeriods: rows(
        json['covered_periods'],
        ReopenImpactPeriod.fromJson,
      ),
      affectedUnits: rows(json['affected_units'], ReopenImpactUnit.fromJson),
      affectedUnitCount: (json['affected_unit_count'] as num?)?.toInt() ?? 0,
      threshold: (json['threshold'] as num?)?.toInt() ?? 10,
      exceedsThreshold: json['exceeds_threshold'] == true,
      suggestAdjustment: json['suggest_adjustment'] == true,
    );
  }
}

/// A request to reopen a closed billing period, as returned by
/// `GET /api/v1/dues/period-reopen-requests`.
class PeriodReopenRequest {
  final String id;
  final String periodId;
  final String? periodName;

  /// Later closed months the same request reopens (RO-1, RC-7).
  final List<String> additionalPeriodIds;
  final String reason;
  final String requestedBy;

  /// The requester's name and role code, when the account is known.
  final String? requestedByName;
  final String? requestedByRole;
  final DateTime? requestedAt;
  final String status;
  final String? decidedBy;
  final String? decisionNote;
  final DateTime? decidedAt;

  /// The signed-in user filed this request.
  final bool requestedByCaller;

  /// The server would accept an approval or rejection from the signed-in user.
  final bool callerCanDecide;

  const PeriodReopenRequest({
    required this.id,
    required this.periodId,
    this.periodName,
    this.additionalPeriodIds = const [],
    required this.reason,
    required this.requestedBy,
    this.requestedByName,
    this.requestedByRole,
    required this.status,
    this.requestedAt,
    this.decidedBy,
    this.decisionNote,
    this.decidedAt,
    this.requestedByCaller = false,
    this.callerCanDecide = true,
  });

  bool get isPending => status == 'PENDING';

  factory PeriodReopenRequest.fromJson(Map<String, dynamic> json) =>
      PeriodReopenRequest(
        id: (json['id'] ?? '').toString(),
        periodId: (json['period_id'] ?? '').toString(),
        periodName: json['period_name']?.toString(),
        additionalPeriodIds: [
          if (json['additional_period_ids'] is List)
            for (final id in json['additional_period_ids'] as List)
              id.toString(),
        ],
        reason: (json['reason'] ?? '').toString(),
        requestedBy: (json['requested_by'] ?? '').toString(),
        requestedByName: json['requested_by_name']?.toString(),
        requestedByRole: json['requested_by_role']?.toString(),
        requestedAt: DateTime.tryParse((json['requested_at'] ?? '').toString()),
        status: (json['status'] ?? '').toString(),
        decidedBy: json['decided_by']?.toString(),
        decisionNote: json['decision_note']?.toString(),
        decidedAt: DateTime.tryParse((json['decided_at'] ?? '').toString()),
        requestedByCaller: json['requested_by_caller'] == true,
        callerCanDecide: json['caller_can_decide'] != false,
      );
}
