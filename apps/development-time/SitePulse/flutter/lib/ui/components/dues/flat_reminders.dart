import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../l10n/reminder_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';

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
  if (statuses.contains('PARTIAL') ||
      (statuses.contains('SENT') &&
          statuses.any((status) => status != 'SENT' && status != 'ALREADY_SENT'))) {
    return 'PARTIAL';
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
  final overdueDebtors = flat.openDebtors
      .where((d) => (d.overdueAmount ?? Decimal.zero) > Decimal.zero)
      .toList();
  final reminderNames = overdueDebtors.map((d) => d.name).toSet().join(' · ');
  final reminderAmount = overdueDebtors.fold<Decimal>(
    Decimal.zero, (sum, debtor) => sum + (debtor.overdueAmount ?? Decimal.zero),
  );
  final confirmed = await showSpConfirmDialog(
    context,
    title: AppStrings.singleReminderTitle,
    message: AppStrings.singleReminderConfirmMessage(
      unitLabel: flat.flatDesc,
      residentLabel: reminderNames.isEmpty ? flat.debtorLabel : reminderNames,
      formattedTotal: formatTry(reminderAmount > Decimal.zero ? reminderAmount : listedFlatAmount(flat)),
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
      'PARTIAL' => (ReminderStrings.partial, ToastKind.warning),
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
    return status == 'SENT' || status == 'ALREADY_SENT' || status == 'PARTIAL';
  } catch (error) {
    SpToast.showOn(
      messenger,
      AppStrings.userErrorMessage(error),
      ToastKind.error,
    );
    return false;
  }
}

/// Marks a unit whose reminder already went out today.
Widget remindedTodayBadge(FlatPaymentStatus flat) => testId(
  'dues_reminded_today_${flat.id}',
  const SpStatusBadge(
    label: 'Bugün hatırlatıldı',
    tone: SpTone.info,
    icon: Icons.mark_email_read_outlined,
  ),
);

/// The whole open debt of a unit: this period's open amount plus arrears.
Decimal listedFlatAmount(FlatPaymentStatus flat) =>
    flat.openDebtsByRole.isNotEmpty
    ? flat.totalOpenDebt
    : flat.hasOlderDebt
    ? (flat.isPaid ? Decimal.zero : flat.amountDue) + flat.olderDebt
    : flat.amountDue;
