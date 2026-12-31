import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/money_rounding.dart';

/// Before/after text for the picked due, or `null` while it is unknown.
String? correctionImpactText({
  required AccrualCorrectionKind kind,
  required Decimal? before,
  required Decimal? entered,
  required Decimal? sharesTotal,
  Decimal? creditLimit,
  Decimal? paid,
  Decimal? paidPenalty,
  Decimal? lateFee,
}) {
  if (before == null) return null;
  // A refused amount (non-positive or >2 decimal places) has no effect to preview.
  if (kind.requiresScalarAmount &&
      entered != null &&
      (entered <= Decimal.zero || entered.scale > 2)) {
    return null;
  }
  if (kind == AccrualCorrectionKind.creditNote &&
      creditLimit != null &&
      entered != null &&
      entered >= creditLimit) {
    return null;
  }
  if (kind.usesReplacementShares &&
      sharesTotal != null &&
      (sharesTotal <= Decimal.zero ||
          (creditLimit != null && sharesTotal > creditLimit))) {
    return null;
  }
  final Decimal? after = switch (kind) {
    AccrualCorrectionKind.creditNote =>
      entered == null ? null : before - entered,
    _ when kind.usesReplacementShares => sharesTotal,
    _ when kind.requiresScalarAmount => entered,
    AccrualCorrectionKind.reissue => before,
    _ => Decimal.zero,
  };
  if (after == null) return null;
  // As the server plans it: every kind but a credit note cancels the due, and a
  // transfer of less than the principal is booked as a credit note.
  final cancels =
      kind != AccrualCorrectionKind.creditNote &&
      !(kind == AccrualCorrectionKind.responsibilityTransfer &&
          creditLimit != null &&
          after < creditLimit);
  // A cancellation also returns what was already paid and drops the late fee.
  final advance = cancels
      ? (paid ?? Decimal.zero)
      : (after < Decimal.zero ? -after : Decimal.zero) +
            _paidFeeExcess(before - after, creditLimit, lateFee, paidPenalty);
  final net = after < Decimal.zero ? Decimal.zero : after;
  return 'Kalan anapara: ${formatTry(before)} → ${formatTry(net)} '
      '(fark ${formatTry(net - before)})'
      '${advance > Decimal.zero ? '\nAvansa aktarılacak: ${formatTry(advance)}' : ''}'
      '${cancels && lateFee != null && lateFee > Decimal.zero ? '\nİptal edilecek gecikme tazminatı: ${formatTry(lateFee)}' : ''}';
}

/// A credit note scales the late fee with the principal (rounded half to even);
/// what was paid above the new fee moves to advance too.
Decimal _paidFeeExcess(
  Decimal credited,
  Decimal? principal,
  Decimal? lateFee,
  Decimal? paidPenalty,
) {
  if (principal == null ||
      principal <= Decimal.zero ||
      lateFee == null ||
      paidPenalty == null) {
    return Decimal.zero;
  }
  final newFee = roundMoneyRational(
    (lateFee * (principal - credited)) / principal,
  );
  return paidPenalty > newFee ? paidPenalty - newFee : Decimal.zero;
}

