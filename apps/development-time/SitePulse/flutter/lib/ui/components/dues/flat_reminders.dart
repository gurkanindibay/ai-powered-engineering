import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';
import '../../features/payments/views/payment_tracking_page.dart';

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

/// Asks for confirmation, sends the reminders of [flat] and reports the result.
/// Returns true when a reminder is now on record for today.
Future<bool> confirmAndSendFlatReminder(
  BuildContext context,
  FlatPaymentStatus flat, [
  PaymentsPhase3Repository? repository,
]) async {
  final confirmed = await showSpConfirmDialog(
    context,
    title: AppStrings.singleReminderTitle,
    message: AppStrings.singleReminderConfirmMessage(
      unitLabel: flat.flatDesc,
      residentLabel: flat.residentLabel,
      formattedTotal: formatTry(flat.amountDue + flat.olderDebt),
      channel: AppStrings.reminderChannelEmail,
    ),
    confirmLabel: AppStrings.reminderActionLabel,
    confirmKey: 'btn_confirm_remind_${flat.id}',
  );
  if (!confirmed || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final repo = repository ?? RepositoryRegistry.paymentsPhase3();
  try {
    final status = await sendFlatReminders(repo, flat);
    final (message, kind) = switch (status) {
      'SENT' => (
        AppStrings.reminderSentMessage(flat.flatDesc),
        ToastKind.success,
      ),
      'ALREADY_SENT' => (
        '${flat.flatDesc}: ${AppStrings.reminderAlreadySentToday}',
        ToastKind.info,
      ),
      _ => (
        AppStrings.reminderSendFailedMessage(flat.flatDesc, status),
        ToastKind.warning,
      ),
    };
    SpToast.showOn(messenger, message, kind);
    return status == 'SENT' || status == 'ALREADY_SENT';
  } catch (error) {
    SpToast.showOn(
      messenger,
      AppStrings.userErrorMessage(error),
      ToastKind.error,
    );
    return false;
  }
}

/// Opens the manual collection form prefilled for [flat].
void openFlatCollection(
  BuildContext context,
  DashboardController controller,
  FlatPaymentStatus flat,
  VoidCallback onSaved,
) {
  final olderOnly = flat.isPaid;
  PaymentTrackingActions.openRecordManualPayment(
    context,
    controller: controller,
    initialUnitId: flat.id,
    initialRole: olderOnly && flat.overdueDebtorTypes.length == 1
        ? flat.overdueDebtorTypes.single
        : null,
    initialAmount: olderOnly ? flat.olderDebt : null,
    targetPeriod: olderOnly ? null : controller.selectedDuesMonth,
    periodFlats: [flat],
    onSaved: () => onSaved(),
  );
}
