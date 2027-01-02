import '../models/dues_models.dart';
import '../models/fiscal_year_models.dart';
import '../models/fiscal_year_document_models.dart';
import '../models/management_term_models.dart';
import '../models/payments_phase2_models.dart';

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

  /// Y1: starts closing an ended `OPEN` year when the scheduler has not yet.
  Future<void> startFiscalYearClose(int year);

  /// [reasons] maps each warning check id to the reason the closer wrote.
  Future<void> closeFiscalYear(int year, Map<String, String> reasons);

  Future<List<AccountableManager>> accountableManagers(int year);
  Future<List<ElectionCandidate>> electionCandidates();

  /// Draft and provisional budgets of later years that the decision on [year]
  /// can adopt (TM-11).
  Future<List<OperatingBudget>> adoptableBudgets(int year);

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
    AssemblyBudgetAdoption? budget,
  });
}

/// Snapshot documents and audit operations used from the fiscal year page.
abstract interface class FiscalYearDocumentRepository {
  Future<List<int>> yearEndPack(int year);
  Future<List<FiscalYearUnitStatement>> annualUnitStatements(int year);
  Future<List<int>> annualUnitStatementsPdf(int year);
  Future<FiscalYearUnitStatement> annualUnitStatement(int year, String unitId);
  Future<List<int>> annualUnitStatementPdf(int year, String unitId);
  Future<FiscalYearAuditReport> auditReport(int year);
  Future<List<int>> auditReportPdf(int year);
  Future<FiscalYearAuditReport> signAuditReport(
    int year, {
    FiscalYearAuditVote? vote,
    String? summary,
    String? dissentNote,
    bool noIndependentReview = false,
  });
  Future<FiscalYearSettings> fiscalYearSettings();
  Future<FiscalYearSettings> updateFiscalYearSettings(int startMonth);
  Future<bool> updateAuditBoardSettings(bool unanimityRequired);
}
