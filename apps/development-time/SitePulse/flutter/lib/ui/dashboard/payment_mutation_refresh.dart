part of 'dashboard_controller.dart';

final Expando<int> _siteManagerOverviewRequestGenerations = Expando<int>();

int _startSiteManagerOverviewRequest(Object controller) {
  final generation = (_siteManagerOverviewRequestGenerations[controller] ?? 0) + 1;
  _siteManagerOverviewRequestGenerations[controller] = generation;
  return generation;
}

bool _isCurrentSiteManagerOverviewRequest(Object controller, int generation) =>
    _siteManagerOverviewRequestGenerations[controller] == generation;

Future<bool> _prepareSiteManagerOverviewUpdate(
  _PaymentMutationRefreshController controller,
  int generation,
  String siteId,
  bool includeAncillaryData,
) async {
  if (includeAncillaryData && siteId.isNotEmpty) {
    await controller.fetchPendingRegistrations(siteId: siteId);
  }
  return _isCurrentSiteManagerOverviewRequest(controller, generation);
}

extension _DashboardControllerPaymentMutationRefresh on _PaymentMutationRefreshController {
  Future<void> _refreshAfterPaymentMutation(String siteId) async {
    await fetchPaymentStream(siteId: siteId);
    await fetchDebtAgingReport(siteId: siteId);
    await fetchSiteManagerOverview(
      siteId: siteId,
      period: _selectedDuesMonth.isNotEmpty ? _selectedDuesMonth : null,
      includeAncillaryData: false,
    );
  }
}
