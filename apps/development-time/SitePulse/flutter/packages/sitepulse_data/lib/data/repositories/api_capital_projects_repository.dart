import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';

import '../datasources/capital_projects_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// [CapitalProjectsRepository] backed by [CapitalProjectsRemoteDatasource].
class ApiCapitalProjectsRepository implements CapitalProjectsRepository {
  final CapitalProjectsRemoteDatasource _datasource;

  ApiCapitalProjectsRepository({
    SitePulseApiClient? client,
    CapitalProjectsRemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? CapitalProjectsRemoteDatasource(client: client);

  @override
  Future<List<CapitalProjectItem>> projects({String? siteId}) =>
      _datasource.projects(siteId: siteId);

  @override
  Future<CapitalProjectItem> project(String projectId) =>
      _datasource.project(projectId);

  @override
  Future<List<CapitalProjectInstallmentItem>> installments(String projectId) =>
      _datasource.installments(projectId);

  @override
  Future<List<CapitalContractorDisbursementItem>> disbursements(
    String projectId,
  ) => _datasource.disbursements(projectId);

  @override
  Future<List<UnitCapitalShareItem>> unitShares(String projectId) =>
      _datasource.unitShares(projectId);

  @override
  Future<List<int>> auditExportCsv(String projectId) =>
      _datasource.auditExportCsv(projectId);

  @override
  Future<CapitalProjectItem> createProject(CapitalProjectDraft draft) =>
      _datasource.createProject(draft);

  @override
  Future<CapitalProjectItem> updateProject(
    String projectId,
    CapitalProjectDraft draft, {
    String? decisionReference,
  }) => _datasource.updateProject(
    projectId,
    draft,
    decisionReference: decisionReference,
  );

  @override
  Future<CapitalProjectItem> cancelProject(String projectId, String reason) =>
      _datasource.cancelProject(projectId, reason);

  @override
  Future<Map<String, dynamic>> accrueInstallment(
    String projectId,
    int installmentNumber,
  ) => _datasource.accrueInstallment(projectId, installmentNumber);

  @override
  Future<CapitalContractorDisbursementItem> recordDisbursement(
    String projectId,
    CapitalDisbursementDraft draft,
  ) => _datasource.recordDisbursement(projectId, draft);
}
