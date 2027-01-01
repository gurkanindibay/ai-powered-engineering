import 'package:decimal/decimal.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/money_rounding.dart';

String correctionDebtorLabel(String debtorType) => switch (debtorType) {
  'TENANT' => 'Kiracı',
  'OWNER' => 'Kat Maliki',
  _ => debtorType,
};

/// Late fee a replacement share keeps at approval: the original debtor's
/// reduced share keeps the proportional fee, a new debtor starts without one.
Decimal correctionShareLateFee(AccrualCorrection correction, int index) {
  if (index < 0 || index >= correction.replacementShares.length) {
    return Decimal.zero;
  }
  if (!correction.kind.contains('REISSUE') &&
      correction.kind != 'RESPONSIBILITY_TRANSFER') {
    return Decimal.zero;
  }
  final share = correction.replacementShares[index];
  final before = correction.principalBefore;
  final penalty = correction.penaltyBefore ?? Decimal.zero;
  if (before == null || before <= Decimal.zero || penalty <= Decimal.zero) {
    return Decimal.zero;
  }
  if (share.debtorType != correction.debtorType || share.amount >= before) {
    return Decimal.zero;
  }
  final name = index < correction.shareNames.length
      ? correction.shareNames[index]
      : '';
  if (correction.debtorName.isNotEmpty &&
      name.isNotEmpty &&
      name != correction.debtorName) {
    return Decimal.zero;
  }
  return roundMoneyRational((penalty * share.amount) / before);
}

/// One owner's (or tenant's) share as "name: principal + fee = total".
String correctionShareOwedLine(AccrualCorrection correction, int index) {
  final share = correction.replacementShares[index];
  final name = index < correction.shareNames.length
      ? correction.shareNames[index]
      : '';
  final label = [
    correctionDebtorLabel(share.debtorType),
    if (name.isNotEmpty) name,
  ].join(' ');
  final fee = correctionShareLateFee(correction, index);
  if (fee > Decimal.zero) {
    return '$label: ${formatTry(share.amount)} + ${formatTry(fee)} gecikme = '
        '${formatTry(share.amount + fee)}';
  }
  final suffix = correction.kind == 'SPLIT_REISSUE' ? ' (gecikme yok)' : '';
  return '$label: ${formatTry(share.amount)}$suffix';
}

/// What each debtor will owe after approval, including any late fee.
List<String> correctionOwedLines(AccrualCorrection correction) {
  if (correction.newDebts.isNotEmpty) {
    return [
      for (final debt in correction.newDebts)
        '${[correctionDebtorLabel(debt.debtorType), if (debt.debtorName.isNotEmpty) debt.debtorName].join(' ')}: ${formatTry(debt.amount)}'
            '${debt.lateFee > Decimal.zero ? ' + ${formatTry(debt.lateFee)} gecikme = ${formatTry(debt.amount + debt.lateFee)}' : ''}',
    ];
  }
  return [
    for (var i = 0; i < correction.replacementShares.length; i++)
      correctionShareOwedLine(correction, i),
  ];
}

/// Old liability to new shares, for the approval confirmation dialog.
String correctionOwedSummary(AccrualCorrection correction) {
  final lines = correctionOwedLines(correction);
  if (lines.isEmpty) return '';
  final before = correction.principalBefore;
  final penalty = correction.penaltyBefore ?? Decimal.zero;
  final oldLine = before == null
      ? null
      : 'Önce: anapara ${formatTry(before)}'
            '${penalty > Decimal.zero ? ' + ${formatTry(penalty)} gecikme = ${formatTry(before + penalty)}' : ''}';
  return [
    if (oldLine != null) oldLine,
    'Onaydan sonra her borçlu için:',
    ...lines,
  ].join('\n');
}
