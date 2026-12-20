part of 'dashboard_controller.dart';

/// Compatibility forwarding API while feature views migrate to their controller.
extension DashboardControllerCapital on DashboardController {
  Future<List<CapitalProjectItem>> fetchResidentCapitalProjects(String siteId) =>
      capitalProjectsController.fetchResidentCapitalProjects(siteId);

  Future<ResidentCapitalProjectDetails?> fetchResidentCapitalProjectDetails(
    String projectId,
  ) => capitalProjectsController.fetchResidentCapitalProjectDetails(projectId);

  Future<List<CapitalProjectItem>> fetchCapitalProjects({String? siteId}) =>
      capitalProjectsController.fetchCapitalProjects(
        siteId: siteId ?? _currentManagedSite?.id,
      );

  Future<void> selectCapitalProject(CapitalProjectItem project) =>
      capitalProjectsController.selectCapitalProject(project);

  Future<List<CapitalProjectInstallmentItem>> fetchCapitalInstallments(
    String projectId,
  ) => capitalProjectsController.fetchCapitalInstallments(projectId);

  Future<List<CapitalContractorDisbursementItem>> fetchCapitalDisbursements(
    String projectId,
  ) => capitalProjectsController.fetchCapitalDisbursements(projectId);

  Future<List<int>?> exportCapitalProjectAudit(String projectId) =>
      capitalProjectsController.exportCapitalProjectAudit(projectId);

  Future<List<UnitCapitalShareItem>> fetchUnitCapitalShares(String projectId) =>
      capitalProjectsController.fetchUnitCapitalShares(projectId);

  Future<CapitalProjectItem?> createCapitalProject({
    String? siteId,
    required String title,
    String? category,
    String? description,
    required Decimal totalBudget,
    String? allocationBasis,
    DateTime? targetStartDate,
    DateTime? targetCompletionDate,
    String? contractorName,
    String? contractorTaxNo,
    String? contractorIban,
    Decimal? contractAmount,
    List<Map<String, dynamic>>? installments,
  }) => capitalProjectsController.createCapitalProject(
    siteId: siteId ?? _currentManagedSite?.id,
    title: title,
    category: category,
    description: description,
    totalBudget: totalBudget,
    allocationBasis: allocationBasis,
    targetStartDate: targetStartDate,
    targetCompletionDate: targetCompletionDate,
    contractorName: contractorName,
    contractorTaxNo: contractorTaxNo,
    contractorIban: contractorIban,
    contractAmount: contractAmount,
    installments: installments,
  );

  Future<Map<String, dynamic>> accrueCapitalInstallment(
    String projectId,
    int installmentNumber,
  ) => capitalProjectsController.accrueCapitalInstallment(
    projectId,
    installmentNumber,
  );

  Future<CapitalContractorDisbursementItem?> recordCapitalDisbursement(
    String projectId, {
    required String milestoneName,
    String? invoiceNumber,
    required Decimal amount,
    DateTime? disbursementDate,
    required String recipientName,
    required String recipientIban,
    String? paymentReference,
    String? disbursementMethod,
    String? notes,
  }) => capitalProjectsController.recordCapitalDisbursement(
    projectId,
    milestoneName: milestoneName,
    invoiceNumber: invoiceNumber,
    amount: amount,
    disbursementDate: disbursementDate,
    recipientName: recipientName,
    recipientIban: recipientIban,
    paymentReference: paymentReference,
    disbursementMethod: disbursementMethod,
    notes: notes,
  );
}
