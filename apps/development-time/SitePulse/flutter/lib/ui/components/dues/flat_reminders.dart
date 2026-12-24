import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

/// Reminds each role that owes overdue debt on [flat], so a tenant's debt is
/// never chased from the owner. Returns the first failing status, else `SENT`
/// when anything was sent, else `ALREADY_SENT`.
Future<String> sendFlatReminders(
  PaymentsPhase3Repository repository,
  FlatPaymentStatus flat,
) async {
  final debtors = flat.overdueDebtorTypes.isNotEmpty
      ? flat.overdueDebtorTypes
      : flat.collectableDueIds.isNotEmpty
      ? flat.collectableDueIds.keys.toList()
      : const ['OWNER'];
  final statuses = <String>[];
  for (final debtorType in debtors) {
    statuses.add(
      await repository.sendCollectionReminder(flat.id, debtorType: debtorType),
    );
  }
  return statuses.firstWhere(
    (status) => status != 'SENT' && status != 'ALREADY_SENT',
    orElse: () => statuses.contains('SENT') ? 'SENT' : 'ALREADY_SENT',
  );
}
