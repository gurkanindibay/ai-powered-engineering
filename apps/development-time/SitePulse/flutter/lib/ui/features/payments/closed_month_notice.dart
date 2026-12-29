import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../components/tr_formats.dart';

/// What a manager must know before or after collecting for a closed month, or
/// null when [periodName] is not closed.
String? closedMonthNotice(
  Iterable<DuesPeriodItem> periods,
  String periodName,
  DateTime bookedOn,
) {
  final status = findDuesPeriod(periods, periodName)?.periodStatus;
  if (status != DuesPeriodStatus.closed && status != DuesPeriodStatus.locked) {
    return null;
  }
  final day = bookedOn.day.toString().padLeft(2, '0');
  final month = bookedOn.month.toString().padLeft(2, '0');
  final booked = trMonthLabel('${bookedOn.year}-$month');
  return '$periodName dönemi kapalı; kapanış raporu değişmez. Tahsilat '
      '$day.$month.${bookedOn.year} tarihiyle $booked ayına kaydedilir.';
}

/// The dues period name (e.g. `Eylül 2026`) that [date] falls in.
String closedPeriodName(DateTime date) =>
    trMonthLabel('${date.year}-${date.month.toString().padLeft(2, '0')}');

/// The notice for every closed month among [periodNames], or null.
String? closedMonthsNotice(
  Iterable<DuesPeriodItem> periods,
  Iterable<String> periodNames,
  DateTime bookedOn,
) {
  final notices = periodNames
      .toSet()
      .map((name) => closedMonthNotice(periods, name, bookedOn))
      .nonNulls;
  return notices.isEmpty ? null : notices.join('\n');
}
