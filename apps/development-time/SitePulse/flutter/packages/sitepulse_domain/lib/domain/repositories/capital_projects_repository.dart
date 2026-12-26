import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Data boundary for capital-project summaries, schedules, and disbursements.
abstract interface class CapitalProjectsRepository {
  Future<List<CapitalProjectItem>> projects({String? siteId});

  Future<CapitalProjectItem> project(String projectId);

  Future<List<CapitalProjectInstallmentItem>> installments(String projectId);

  Future<List<CapitalContractorDisbursementItem>> disbursements(
    String projectId,
  );

  Future<List<UnitCapitalShareItem>> unitShares(String projectId);

  /// CSV bytes of the tenant-scoped project audit report (schedule,
  /// disbursements and the actors who created and authorized them).
  Future<List<int>> auditExportCsv(String projectId);

  Future<CapitalProjectItem> createProject(CapitalProjectDraft draft);

  /// Edits a project; after the first accrual a budget change needs
  /// [decisionReference].
  Future<CapitalProjectItem> updateProject(
    String projectId,
    CapitalProjectDraft draft, {
    String? decisionReference,
  });

  Future<CapitalProjectItem> cancelProject(String projectId, String reason);

  Future<Map<String, dynamic>> accrueInstallment(
    String projectId,
    int installmentNumber,
  );

  Future<CapitalContractorDisbursementItem> recordDisbursement(
    String projectId,
    CapitalDisbursementDraft draft,
  );
}
