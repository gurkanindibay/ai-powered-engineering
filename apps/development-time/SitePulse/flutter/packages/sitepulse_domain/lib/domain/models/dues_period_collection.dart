part of 'dues_models.dart';

class DuesPeriodCollection {
  final String periodId;
  final Decimal accrued;
  final Decimal collectedByClose;
  final Decimal collectedAfterClose;
  final Decimal lateFeesAfterClose;
  final Decimal? _chargedLateFeesAfterClose;
  Decimal get chargedLateFeesAfterClose =>
      _chargedLateFeesAfterClose ?? Decimal.zero;
  final Decimal correctionsAfterClose;
  final Decimal currentOutstanding;
  final int unitsOwing;

  /// Share of the accrued amount collected so far, in percent.
  final Decimal collectedPercent;

  const DuesPeriodCollection({
    required this.periodId,
    required this.accrued,
    required this.collectedByClose,
    required this.collectedAfterClose,
    required this.lateFeesAfterClose,
    Decimal? chargedLateFeesAfterClose,
    required this.correctionsAfterClose,
    required this.currentOutstanding,
    required this.unitsOwing,
    required this.collectedPercent,
    this.accruedLateFees,
    this.unchargedUnits = const [],
    this.finding,
    this.latestReview,
    this.perUnit = const [],
  }) : _chargedLateFeesAfterClose = chargedLateFeesAfterClose;

  final List<PeriodUnitCollection> perUnit;

  /// Flats of the site with no accrual in this month.
  final List<String> unchargedUnits;

  /// Late fees inside [accrued]; null or zero when there is no split to show.
  final Decimal? accruedLateFees;

  final PeriodFinding? finding;
  final PeriodReviewEntry? latestReview;

  factory DuesPeriodCollection.fromJson(Map<String, dynamic> json) =>
      DuesPeriodCollection(
        periodId: (json['period_id'] ?? '').toString(),
        unchargedUnits: [
          for (final label in json['uncharged_units'] as List? ?? const [])
            label.toString(),
        ],
        accrued: readDecimal(json, 'accrued'),
        collectedByClose: readDecimal(json, 'collected_by_close'),
        collectedAfterClose: readDecimal(json, 'collected_after_close'),
        lateFeesAfterClose: readDecimal(json, 'late_fees_after_close'),
        chargedLateFeesAfterClose: readDecimal(
          json,
          'charged_late_fees_after_close',
        ),
        correctionsAfterClose: readDecimal(json, 'corrections_after_close'),
        currentOutstanding: readDecimal(json, 'current_outstanding'),
        unitsOwing: (json['units_owing'] as num?)?.toInt() ?? 0,
        collectedPercent: readDecimal(json, 'collected_percent'),
        accruedLateFees: readDecimalOrNull(json, 'accrued_late_fees'),
        latestReview: PeriodReviewEntry.maybe(json['latest_review']),
        finding: json['finding'] == null
            ? null
            : PeriodFinding.fromJson(json['finding'] as Map<String, dynamic>),
        perUnit: [
          for (final row in json['per_unit'] as List<dynamic>? ?? const [])
            PeriodUnitCollection.fromJson(row as Map<String, dynamic>),
        ],
      );
}
