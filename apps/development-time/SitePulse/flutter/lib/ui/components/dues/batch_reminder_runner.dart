import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../payments/unit_balances.dart';
import '../../design_system/sp_feedback.dart';
import 'batch_reminder_dialog.dart';

/// Confirms and sends one reminder per debtor in [brackets], then reports how
/// many went out. Shared by the aging list, the Geciken filter and home.
Future<void> runBatchPaymentReminders(
  BuildContext context, {
  required List<DebtAgingBracketDto> brackets,
  required PaymentsPhase3Repository repository,
  VoidCallback? onRemindersSent,
}) async {
  if (brackets.isEmpty) return;
  final balances = await loadUnitBalances(repository);
  if (!context.mounted) return;
  final confirmed = await showBatchReminderConfirmDialog(
    context,
    brackets: brackets,
    remindedToday: (b) =>
        balances?.remindedToday(b.unitId, b.debtorType) ?? false,
  );
  if (!confirmed || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  var sent = 0;
  var alreadySent = 0;
  var partial = 0;
  var notSent = 0;
  var failed = 0;
  Object? firstError;
  for (final bracket in brackets) {
    try {
      final status = await repository.sendCollectionReminder(
        bracket.unitId,
        debtorType: bracket.debtorType,
      );
      if (status == 'SENT') {
        sent++;
      } else if (status == 'PARTIAL') {
        partial++;
      } else if (status == 'ALREADY_SENT') {
        alreadySent++;
      } else {
        notSent++;
      }
    } catch (error) {
      failed++;
      firstError ??= error;
    }
  }
  if (sent + alreadySent + partial > 0) onRemindersSent?.call();
  if (failed == brackets.length && firstError != null) {
    SpToast.showOn(
      messenger,
      AppStrings.userErrorMessage(firstError),
      ToastKind.error,
    );
    return;
  }
  final problems = notSent + failed + partial;
  final summary = [
    if (sent > 0 || alreadySent == 0) '$sent hatırlatma gönderildi',
    if (alreadySent > 0) '$alreadySent daireye bugün zaten gönderilmişti',
    if (partial > 0) '$partial daireye kısmen gönderildi',
    if (notSent + failed > 0) '${notSent + failed} daire için gönderilemedi',
  ].join(', ');
  SpToast.showOn(
    messenger,
    problems == 0 && alreadySent == 0
        ? 'Tüm borçlu daireler için ödeme hatırlatmaları gönderildi ($sent).'
        : '$summary.',
    problems > 0
        ? ToastKind.warning
        : alreadySent > 0
        ? ToastKind.info
        : ToastKind.success,
  );
}

/// The unpaid amount of [bracket] that is already overdue.
Decimal overduePrincipal(DebtAgingBracketDto bracket) =>
    bracket.overdue1to30Days +
    bracket.overdue31to60Days +
    bracket.overdue60PlusDays;

/// A total in the Turkish money format for a reminder summary.
String reminderAmountLabel(DebtAgingBracketDto bracket) =>
    formatTry(bracket.totalOutstanding);
