import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/reconciliation_confirm_outcome.dart';

/// Computes the local test-mode settlement delta for a matched [flat].
({
  FlatPaymentStatus updatedFlat,
  Decimal debtApplied,
  Decimal advanceCredited,
  bool unitSettled,
})
applyLocalFlatSettlement(FlatPaymentStatus flat, Decimal paymentAmount) {
  if (!flat.isPaid && flat.amountDue > Decimal.zero) {
    final cleared = paymentAmount >= flat.amountDue
        ? flat.amountDue
        : paymentAmount;
    final surplus = paymentAmount > flat.amountDue
        ? paymentAmount - flat.amountDue
        : Decimal.zero;
    final remaining = flat.amountDue - cleared;
    final settled = remaining == Decimal.zero;
    return (
      updatedFlat: flat.copyWith(
        isPaid: settled,
        amountDue: remaining,
        daysOverdue: settled ? 0 : flat.daysOverdue,
        paidDateStr: settled ? 'Banka Ekstresi' : flat.paidDateStr,
        advanceBalance: flat.advanceBalance + surplus,
      ),
      debtApplied: cleared,
      advanceCredited: surplus,
      unitSettled: settled,
    );
  }
  return (
    updatedFlat: flat.copyWith(
      advanceBalance: flat.advanceBalance + paymentAmount,
    ),
    debtApplied: Decimal.zero,
    advanceCredited: paymentAmount,
    unitSettled: true,
  );
}

/// Formats the confirmation toast from the server outcome (or test-mode
/// settlement figures): what was applied to debt, what stays open, and what
/// went to advance.
String buildReconciliationSuccessMessage({
  required Decimal fallbackAmount,
  ReconciliationConfirmOutcome? outcome,
  int rememberedIbansCount = 0,
}) {
  final totalAmount =
      (outcome?.totalAmountCleared != null &&
          outcome!.totalAmountCleared! > Decimal.zero)
      ? outcome.totalAmountCleared!
      : fallbackAmount;
  final ibanNote = rememberedIbansCount > 0
      ? ' (Gönderici IBAN gelecekteki ödemeler için kalıcı olarak eşleştirildi)'
      : '';
  final notif = outcome?.notificationSummary;
  final notifSuffix = (notif == null || notif.isEmpty) ? '' : ' $notif';

  if (outcome == null || !outcome.hasBreakdown) {
    return '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı$ibanNote.$notifSuffix';
  }

  final debtApplied = outcome.debtApplied!;
  final remainingDebt = outcome.remainingDebt!;
  final advanceCredited = outcome.advanceCredited!;

  final String core;
  if (debtApplied > Decimal.zero && remainingDebt > Decimal.zero) {
    final advancePart = advanceCredited > Decimal.zero
        ? ', ${formatTry(advanceCredited)} avans bakiyesine aktarıldı'
        : '';
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı: '
        '${formatTry(debtApplied)} borca işlendi, '
        '${formatTry(remainingDebt)} açık borç kaldı$advancePart$ibanNote.';
  } else if (debtApplied > Decimal.zero && advanceCredited > Decimal.zero) {
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı: '
        '${formatTry(debtApplied)} borca işlendi ve borç kapatıldı, '
        '${formatTry(advanceCredited)} avans bakiyesine aktarıldı$ibanNote.';
  } else if (debtApplied > Decimal.zero) {
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi başarıyla onaylandı: '
        '${formatTry(debtApplied)} borca işlendi ve borç kapatıldı$ibanNote.';
  } else if (advanceCredited > Decimal.zero && remainingDebt > Decimal.zero) {
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı: '
        '${formatTry(advanceCredited)} avans bakiyesine aktarıldı, '
        '${formatTry(remainingDebt)} açık borç kaldı$ibanNote.';
  } else if (advanceCredited > Decimal.zero) {
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı: '
        'açık borç bulunmadığı için ${formatTry(advanceCredited)} avans bakiyesine aktarıldı$ibanNote.';
  } else {
    core =
        '${formatTry(totalAmount)} tutarındaki banka aidat transferi onaylandı$ibanNote.';
  }
  return '$core$notifSuffix';
}
