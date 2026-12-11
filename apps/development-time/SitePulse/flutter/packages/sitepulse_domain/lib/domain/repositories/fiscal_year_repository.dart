import '../models/dues_models.dart';
import '../models/fiscal_year_models.dart';
import '../models/management_term_models.dart';

/// Year page and year close wizard (UX-9, Y2).
abstract class FiscalYearRepository {
  /// The site's fiscal years, newest first.
  Future<List<FiscalYearOverview>> fiscalYears();

  /// [fiscalYears] plus the running years with billing periods (UX-3).
  Future<List<FiscalYearOverview>> fiscalYearTimeline();

  /// The stored year snapshot; null before the year close.
  Future<FiscalYearSnapshot?> fiscalYearSnapshot(int year);

  /// YC1–YC6 for one fiscal year.
  Future<CloseEvaluation> yearCloseChecks(int year);

  Future<FiscalYearSnapshot> yearClosePreview(int year);

  /// [reasons] maps each warning check id to the reason the closer wrote.
  Future<void> closeFiscalYear(int year, Map<String, String> reasons);

  Future<List<AccountableManager>> accountableManagers(int year);
  Future<List<ElectionCandidate>> electionCandidates();

  /// Records a Y4 approval (`APPROVED`) or Y6 rejection (`REJECTED`) linked
  /// to the decisions book.
  Future<FiscalYearAssemblyDecision> recordAssemblyDecision(
    int year, {
    required String outcome,
    required String decidedOn,
    int callNumber = 1,
    int? decisionId,
    String? notes,
    List<ManagerReleaseDecision> managerReleases = const [],
    AssemblyElection? election,
  });
}
