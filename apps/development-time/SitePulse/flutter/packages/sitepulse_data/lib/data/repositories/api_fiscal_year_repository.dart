import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_document_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';

import '../datasources/payments_phase2_remote_datasource.dart';
import '../datasources/payments_phase3_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [FiscalYearRepository] over the finance remote datasource.
class ApiFiscalYearRepository
    implements FiscalYearRepository, FiscalYearDocumentRepository {
  final PaymentsPhase3RemoteDatasource _datasource;

  final PaymentsPhase2RemoteDatasource _budgets;

  ApiFiscalYearRepository({SitePulseApiClient? client})
    : _datasource = PaymentsPhase3RemoteDatasource(client: client),
      _budgets = PaymentsPhase2RemoteDatasource(client: client);

  @override
  Future<List<OperatingBudget>> adoptableBudgets(int year) async => [
    for (final budget in await _budgets.budgets())
      if (budget.isAdoptableAfter(year)) budget,
  ];

  @override
  Future<List<FiscalYearOverview>> fiscalYears() => _datasource.fiscalYears();

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() =>
      _datasource.fiscalYearTimeline();

  @override
  Future<FiscalYearSnapshot?> fiscalYearSnapshot(int year) =>
      _datasource.fiscalYearSnapshot(year);

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) =>
      _datasource.billingYearCloseChecks(year);

  @override
  Future<FiscalYearSnapshot> yearClosePreview(int year) =>
      _datasource.yearClosePreview(year);

  @override
  Future<void> startFiscalYearClose(int year) =>
      _datasource.startFiscalYearClose(year);

  @override
  Future<void> closeFiscalYear(int year, Map<String, String> reasons) =>
      _datasource.closeFiscalYear(year, reasons);

  @override
  Future<List<AccountableManager>> accountableManagers(int year) =>
      _datasource.accountableManagers(year);

  @override
  Future<List<ElectionCandidate>> electionCandidates() =>
      _datasource.assemblyElectionCandidates();

  @override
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
  }) => _datasource.recordFiscalYearAssemblyDecision(
    year,
    outcome: outcome,
    decidedOn: decidedOn,
    callNumber: callNumber,
    decisionId: decisionId,
    notes: notes,
    managerReleases: managerReleases,
    election: election,
    budget: budget,
  );

  @override
  Future<List<int>> yearEndPack(int year) => _datasource.yearEndPack(year);

  @override
  Future<List<FiscalYearUnitStatement>> annualUnitStatements(int year) =>
      _datasource.annualUnitStatements(year);

  @override
  Future<List<int>> annualUnitStatementsPdf(int year) =>
      _datasource.annualUnitStatementsPdf(year);

  @override
  Future<FiscalYearUnitStatement> annualUnitStatement(
    int year,
    String unitId,
  ) => _datasource.annualUnitStatement(year, unitId);

  @override
  Future<List<int>> annualUnitStatementPdf(int year, String unitId) =>
      _datasource.annualUnitStatementPdf(year, unitId);

  @override
  Future<FiscalYearAuditReport> auditReport(int year) =>
      _datasource.auditReport(year);

  @override
  Future<List<int>> auditReportPdf(int year) =>
      _datasource.auditReportPdf(year);

  @override
  Future<FiscalYearAuditReport> signAuditReport(
    int year, {
    FiscalYearAuditVote? vote,
    String? summary,
    String? dissentNote,
    bool noIndependentReview = false,
  }) => _datasource.signAuditReport(
    year,
    vote: vote,
    summary: summary,
    dissentNote: dissentNote,
    noIndependentReview: noIndependentReview,
  );

  @override
  Future<FiscalYearSettings> fiscalYearSettings() =>
      _datasource.fiscalYearSettings();

  @override
  Future<FiscalYearSettings> updateFiscalYearSettings(int startMonth) =>
      _datasource.updateFiscalYearSettings(startMonth);

  @override
  Future<bool> updateAuditBoardSettings(bool unanimityRequired) =>
      _datasource.updateAuditBoardSettings(unanimityRequired);
}
