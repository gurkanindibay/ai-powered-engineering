import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';

import '../datasources/payments_phase3_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [FiscalYearRepository] over the finance remote datasource.
class ApiFiscalYearRepository implements FiscalYearRepository {
  final PaymentsPhase3RemoteDatasource _datasource;

  ApiFiscalYearRepository({SitePulseApiClient? client})
    : _datasource = PaymentsPhase3RemoteDatasource(client: client);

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
  }) => _datasource.recordFiscalYearAssemblyDecision(
    year,
    outcome: outcome,
    decidedOn: decidedOn,
    callNumber: callNumber,
    decisionId: decisionId,
    notes: notes,
    managerReleases: managerReleases,
    election: election,
  );
}
