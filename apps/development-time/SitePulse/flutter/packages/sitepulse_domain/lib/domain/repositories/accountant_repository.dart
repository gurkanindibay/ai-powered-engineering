import '../models/accountant_models.dart';
import '../models/dues_models.dart';

/// Accountant board across sites (UX-7, RL-1).
abstract class AccountantRepository {
  /// One row per assigned site, the most overdue first.
  Future<List<AccountantBoardRow>> board();

  /// Makes [siteId] the session's site; later requests read and write it.
  Future<void> openSite(String siteId);

  /// Billing periods of the session's site.
  /// A null [siteId] selects the authenticated caller's current site.
  Future<List<DuesPeriodItem>> periods(String? siteId);

  /// Records an auditor's review of a closed billing period.
  Future<void> reviewPeriod(String periodId, String status, {String? comment});

  /// Figures the month close wizard previews; null when they cannot be loaded.
  Future<DuesPeriodSummary?> periodSummary(String periodId);
}
