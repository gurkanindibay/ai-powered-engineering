part of 'dashboard_controller.dart';

extension DashboardControllerPaymentMutationRefresh on _PaymentMutationRefreshController {
  Future<void> _refreshAfterPaymentMutation(String siteId) async {
    await fetchPaymentStream(siteId: siteId);
    await fetchDebtAgingReport(siteId: siteId);
    await fetchSiteManagerOverview(
      siteId: siteId,
      period: _selectedDuesMonth.isNotEmpty ? _selectedDuesMonth : null,
    );
  }
}
