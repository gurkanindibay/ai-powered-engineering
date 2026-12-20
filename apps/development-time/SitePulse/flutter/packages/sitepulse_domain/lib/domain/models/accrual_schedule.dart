/// Site-level recurring dues accrual schedule (STORY-07-10).
///
/// Mirrors `backend/crates/sitepulse-domain/src/domain/accrual_schedule.rs`.
class AccrualSchedule {
  static const int minAccrualDay = 1;
  static const int maxAccrualDay = 28;
  static const int minDueDay = 1;
  static const int maxDueDay = 31;
  static const int maxGraceDays = 30;
  static const int minCatchUpMonths = 1;
  static const int maxCatchUpMonths = 60;

  /// Day of month the period is accrued (1 to 28).
  final int accrualDay;

  /// Day of month dues are due (1 to 31; capped to month end on short months).
  final int dueDay;

  /// Days after due date before late fee applies (0 to 30).
  final int graceDays;

  /// Maximum number of missed months the scheduler catches up (1 to 60).
  final int catchUpLimitMonths;

  /// Optional first date the site was billed; starts catch-up when no period exists yet.
  final DateTime? goLiveDate;

  const AccrualSchedule({
    required this.accrualDay,
    required this.dueDay,
    required this.graceDays,
    required this.catchUpLimitMonths,
    this.goLiveDate,
  });

  const AccrualSchedule.defaults()
    : accrualDay = 1,
      dueDay = 15,
      graceDays = 0,
      catchUpLimitMonths = 12,
      goLiveDate = null;

  factory AccrualSchedule.fromJson(Map<String, dynamic> json) {
    final goLiveRaw = json['go_live_date']?.toString();
    return AccrualSchedule(
      accrualDay: (json['accrual_day'] as num?)?.toInt() ?? 1,
      dueDay: (json['due_day'] as num?)?.toInt() ?? 15,
      graceDays: (json['grace_days'] as num?)?.toInt() ?? 0,
      catchUpLimitMonths:
          (json['catch_up_limit_months'] as num?)?.toInt() ?? 12,
      goLiveDate: goLiveRaw == null || goLiveRaw.isEmpty
          ? null
          : DateTime.tryParse(goLiveRaw),
    );
  }

  Map<String, dynamic> toJson() => {
    'accrual_day': accrualDay,
    'due_day': dueDay,
    'grace_days': graceDays,
    'catch_up_limit_months': catchUpLimitMonths,
    'go_live_date': goLiveDate == null ? null : _formatDateOnly(goLiveDate!),
  };

  AccrualSchedule copyWith({
    int? accrualDay,
    int? dueDay,
    int? graceDays,
    int? catchUpLimitMonths,
    DateTime? Function()? goLiveDate,
  }) => AccrualSchedule(
    accrualDay: accrualDay ?? this.accrualDay,
    dueDay: dueDay ?? this.dueDay,
    graceDays: graceDays ?? this.graceDays,
    catchUpLimitMonths: catchUpLimitMonths ?? this.catchUpLimitMonths,
    goLiveDate: goLiveDate == null ? this.goLiveDate : goLiveDate(),
  );

  /// Validates bounds matching the backend domain rules.
  String? validate() {
    if (accrualDay < minAccrualDay || accrualDay > maxAccrualDay) {
      return 'Tahakkuk günü $minAccrualDay ile $maxAccrualDay arasında olmalıdır.';
    }
    if (dueDay < minDueDay || dueDay > maxDueDay) {
      return 'Son ödeme günü $minDueDay ile $maxDueDay arasında olmalıdır.';
    }
    if (graceDays < 0 || graceDays > maxGraceDays) {
      return 'Ek süre en fazla $maxGraceDays gün olabilir.';
    }
    if (catchUpLimitMonths < minCatchUpMonths ||
        catchUpLimitMonths > maxCatchUpMonths) {
      return 'Geriye dönük telafi sınırı $minCatchUpMonths ile $maxCatchUpMonths ay arasında olmalıdır.';
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccrualSchedule &&
          accrualDay == other.accrualDay &&
          dueDay == other.dueDay &&
          graceDays == other.graceDays &&
          catchUpLimitMonths == other.catchUpLimitMonths &&
          _sameDate(goLiveDate, other.goLiveDate);

  @override
  int get hashCode => Object.hash(
    accrualDay,
    dueDay,
    graceDays,
    catchUpLimitMonths,
    goLiveDate == null ? null : _formatDateOnly(goLiveDate!),
  );

  static bool _sameDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static String _formatDateOnly(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }
}
