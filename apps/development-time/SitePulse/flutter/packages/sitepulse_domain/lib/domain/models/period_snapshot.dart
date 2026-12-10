import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// Financial values captured at a particular closing, never live values.
class PeriodSnapshot {
  const PeriodSnapshot({
    required this.version,
    required this.closedBy,
    required this.closedAt,
    required this.accrued,
    required this.collected,
    required this.outstanding,
    required this.corrections,
  });

  final int version;
  final String closedBy;
  final DateTime closedAt;
  final Decimal accrued;
  final Decimal collected;
  final Decimal outstanding;
  final Decimal corrections;

  factory PeriodSnapshot.fromJson(Map<String, dynamic> json) => PeriodSnapshot(
    version: (json['snapshot_version'] as num).toInt(),
    closedBy: json['closed_by'] as String,
    closedAt: DateTime.parse(json['closed_at'] as String),
    accrued: readDecimal(json, 'accrued'),
    collected: readDecimal(json, 'collected'),
    outstanding: readDecimal(json, 'outstanding'),
    corrections: readDecimal(json, 'corrections'),
  );
}
