part of 'dues_models.dart';

/// The latest recorded review of a closed period: who, when and why.
class PeriodReviewEntry {
  final String status;
  final String? comment;
  final String authorName;
  final DateTime recordedAt;

  const PeriodReviewEntry({
    required this.status,
    this.comment,
    required this.authorName,
    required this.recordedAt,
  });

  static PeriodReviewEntry? maybe(Object? json) => json == null
      ? null
      : PeriodReviewEntry.fromJson(json as Map<String, dynamic>);

  factory PeriodReviewEntry.fromJson(Map<String, dynamic> json) =>
      PeriodReviewEntry(
        status: (json['status'] ?? '').toString(),
        comment: json['comment']?.toString(),
        authorName: (json['author_name'] ?? '').toString(),
        recordedAt: DateTime.parse(json['recorded_at'] as String),
      );
}

/// Live collection figures of a billing period, as returned by
/// `GET /api/v1/dues/periods/{id}/collection`. They keep moving after a period
/// is closed; the close snapshot itself never changes.
/// The latest finding an auditor raised on a period.
class PeriodFinding {
  final String comment;
  final String authorName;
  final DateTime recordedAt;

  const PeriodFinding({
    required this.comment,
    required this.authorName,
    required this.recordedAt,
  });

  factory PeriodFinding.fromJson(Map<String, dynamic> json) => PeriodFinding(
    comment: (json['comment'] ?? '').toString(),
    authorName: (json['author_name'] ?? '').toString(),
    recordedAt: DateTime.parse(json['recorded_at'] as String),
  );
}
