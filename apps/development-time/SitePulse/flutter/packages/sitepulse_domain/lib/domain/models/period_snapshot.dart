import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// Shortest "what changed" note the server accepts when a month is closed again.
const int minChangeNoteLength = 10;

bool isValidChangeNote(String? note) =>
    (note?.trim().runes.length ?? 0) >= minChangeNoteLength;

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
    this.changeNote,
    this.closedAtLocal,
    this.lateFees,
  });

  final int version;
  final String closedBy;
  final DateTime closedAt;

  /// [closedAt] on the site's wall clock, when the server sends it.
  final DateTime? closedAtLocal;
  final Decimal accrued;
  final Decimal collected;
  final Decimal outstanding;
  final Decimal corrections;

  /// Late fees inside [accrued], from this version's own flat rows.
  final Decimal? lateFees;

  /// The "what changed" note written when the month was closed again.
  final String? changeNote;

  factory PeriodSnapshot.fromJson(Map<String, dynamic> json) => PeriodSnapshot(
    version: (json['snapshot_version'] as num).toInt(),
    closedBy: json['closed_by'] as String,
    closedAt: DateTime.parse(json['closed_at'] as String),
    closedAtLocal: DateTime.tryParse(json['closed_at_local']?.toString() ?? ''),
    accrued: readDecimal(json, 'accrued'),
    collected: readDecimal(json, 'collected'),
    outstanding: readDecimal(json, 'outstanding'),
    corrections: readDecimal(json, 'corrections'),
    changeNote: json['change_note'] as String?,
    lateFees: (json['per_unit'] as List?)?.fold<Decimal>(
      Decimal.zero,
      (sum, unit) =>
          sum +
          (readDecimalOrNull(unit as Map<String, dynamic>, 'late_fees') ??
              Decimal.zero),
    ),
  );
}
