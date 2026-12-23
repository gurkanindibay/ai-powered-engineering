import 'package:sitepulse/l10n/app_strings.dart';

/// How long ago an application was submitted. [submittedAt] is the server's
/// ISO-8601 instant; any other text is shown as it is.
String submissionAge(String submittedAt, {DateTime? now}) {
  final at = DateTime.tryParse(submittedAt);
  if (at == null) return submittedAt;
  final age = (now ?? DateTime.now()).difference(at);
  if (age.inMinutes < 1) return AppStrings.submittedJustNow;
  if (age.inHours < 1) return AppStrings.submittedMinutesAgo(age.inMinutes);
  if (age.inDays < 1) return AppStrings.submittedHoursAgo(age.inHours);
  return AppStrings.submittedDaysAgo(age.inDays);
}
