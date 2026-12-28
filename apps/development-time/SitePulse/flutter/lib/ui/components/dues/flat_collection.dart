part of 'dues_flats_section.dart';

/// Opens the manual collection form prefilled for [flat].
Future<void> openFlatCollection(
  BuildContext context,
  DashboardController controller,
  FlatPaymentStatus flat,
  VoidCallback onSaved,
) async {
  final debtors = flat.openDebtors;
  final debtor = debtors.length > 1
      ? await showSpSelection<OpenFlatDebtor>(
          context: context,
          title: 'Tahsil edilecek borçluyu seçin',
          options: debtors,
          labelOf: (d) => d.name,
          subtitleOf: (d) => '${d.debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki'} · ${formatTry(d.amount)}',
        )
      : debtors.firstOrNull;
  if (!context.mounted || (debtors.length > 1 && debtor == null)) return;
  if (debtors.isEmpty && !flat.hasOlderDebt && flat.collectableDueIds.isNotEmpty) {
    await PaymentTrackingActions.openRecordManualPayment(
      context,
      controller: controller,
      initialUnitId: flat.id,
      targetPeriod: controller.selectedDuesMonth,
      periodFlats: [flat],
      onSaved: onSaved,
    );
    return;
  }
  await PaymentTrackingActions.openRecordManualPayment(
    context,
    controller: controller,
    initialUnitId: flat.id,
    initialRole: debtor?.debtorType,
    initialAmount: debtor?.amount ?? listedFlatAmount(flat),
    initialPayerName: debtor?.name,
    initialDueIds: debtor?.dueIds ?? const [],
    periodFlats: [flat],
    onSaved: onSaved,
  );
}
