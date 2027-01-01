import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';

import '../../../components/audit_labels.dart';
import '../views/correction_owed_copy.dart';

/// Describes the submitted terms without presenting an uncalculated ledger result.
String correctionApprovalSummary(AccrualCorrection correction) {
  String debtorLabel(String role) => switch (role) {
    'TENANT' => 'Kiracı',
    'OWNER' => 'Kat maliki',
    _ => role,
  };
  return [
    'Daire: ${correction.unitLabel.isEmpty ? correction.unitId : correction.unitLabel}',
    'Dönem: ${correction.period}',
    'Borçlu: ${debtorLabel(correction.debtorType)} ${correction.debtorName}'
        .trim(),
    'İşlem: ${correction.kindLabelTr} · ${formatTry(correction.amount)}',
    if (correction.replacementShares.isNotEmpty) 'Yeni sorumluluk payları',
    for (final (index, share) in correction.replacementShares.indexed)
      '${debtorLabel(share.debtorType)}'
          '${index < correction.shareNames.length && correction.shareNames[index].isNotEmpty ? ' ${correction.shareNames[index]}' : ''}'
          ' · ${formatTry(share.amount)}',
    if (correction.remainingPrincipal case final remaining?)
      'Kalan anapara: ${formatTry(remaining)}',
    if ((correction.advanceCreditEstimate ?? Decimal.zero) > Decimal.zero)
      'Avansa aktarılacak: ${formatTry(correction.advanceCreditEstimate!)}',
    if ((correction.penaltyReversedEstimate ?? Decimal.zero) > Decimal.zero)
      'İptal edilecek gecikme: ${formatTry(correction.penaltyReversedEstimate!)}',
  ].join('\n');
}

/// Card presenting one [AccrualCorrection] request, its replacement shares
/// (when applicable), approval audit details, and manager decision actions.
class AccrualCorrectionCard extends StatelessWidget {
  final AccrualCorrection correction;
  final bool readOnly;
  final bool busy;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  const AccrualCorrectionCard({
    super.key,
    required this.correction,
    this.readOnly = false,
    this.busy = false,
    this.onApprove,
    this.onReject,
  });

  static SpTone _statusTone(AccrualCorrection c) {
    if (c.isApproved) return SpTone.success;
    if (c.isRejected) return SpTone.danger;
    if (c.isPending) return SpTone.warning;
    return SpTone.neutral;
  }

  static IconData _statusIcon(AccrualCorrection c) {
    if (c.isApproved) return Icons.check_circle_outline;
    if (c.isRejected) return Icons.cancel_outlined;
    if (c.isPending) return Icons.hourglass_top_outlined;
    return Icons.info_outline;
  }

  static String _debtorLabel(String debtorType) => switch (debtorType) {
    'TENANT' => 'Kiracı',
    'OWNER' => 'Kat Maliki',
    _ => debtorType,
  };

  static String _debtLabel(CorrectionNewDebt debt) => [
    _debtorLabel(debt.debtorType),
    if (debt.debtorName.isNotEmpty) debt.debtorName,
    formatTry(debt.amount),
    if (debt.lateFee > Decimal.zero)
      '(+ ${formatTry(debt.lateFee)} gecikme = ${formatTry(debt.amount + debt.lateFee)})',
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = AppColors.textSecondary(context);
    final dateFmt = DateFormat('dd.MM.yyyy HH:mm');
    final dayFmt = DateFormat('dd.MM.yyyy');

    return testId(
      'accrual_correction_${correction.id}',
      Card(
        key: Key('accrual_correction_${correction.id}'),
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SpStatusBadge(
                          label: correction.kindLabelTr,
                          tone:
                              correction.parsedKind ==
                                  AccrualCorrectionKind.responsibilityTransfer
                              ? SpTone.accent
                              : SpTone.info,
                        ),
                        SpStatusBadge(
                          label: correction.statusLabelTr,
                          tone: _statusTone(correction),
                          icon: _statusIcon(correction),
                        ),
                        if (correction.selfApproved)
                          const SpStatusBadge(
                            label: 'Tek yönetici onayı',
                            tone: SpTone.neutral,
                            icon: Icons.verified_user_outlined,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    formatTry(correction.amount),
                    style: textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                [
                  'Dönem: ${correction.period}',
                  'Daire: ${correction.unitLabel.isEmpty ? correction.unitId : correction.unitLabel}',
                  '${_debtorLabel(correction.debtorType)}${correction.debtorName.isEmpty ? '' : ': ${correction.debtorName}'}',
                ].join(' · '),
                style: textTheme.bodyMedium,
              ),
              if (correction.principalBefore case final before?) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Anapara: ${formatTry(before)} → ${formatTry(switch (correction.kind) {
                    'CANCEL' => Decimal.zero,
                    'CREDIT_NOTE' => before - correction.amount < Decimal.zero ? Decimal.zero : before - correction.amount,
                    'REISSUE' => correction.amount,
                    'SPLIT_REISSUE' || 'RESPONSIBILITY_TRANSFER' => correction.replacementShares.fold<Decimal>(Decimal.zero, (sum, share) => sum + share.amount),
                    _ => before,
                  })}',
                  style: textTheme.bodySmall?.copyWith(
                    color: SpTone.info.foreground(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (correction.isPending &&
                  (correction.remainingPrincipal != null ||
                      correction.advanceCreditEstimate != null ||
                      correction.penaltyReversedEstimate != null)) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    if (correction.remainingPrincipal case final remaining?)
                      'Kalan anapara: ${formatTry(remaining)}',
                    if ((correction.advanceCreditEstimate ?? Decimal.zero) >
                        Decimal.zero)
                      'Avansa aktarılacak: ${formatTry(correction.advanceCreditEstimate!)}',
                    if ((correction.penaltyReversedEstimate ?? Decimal.zero) >
                        Decimal.zero)
                      'İptal edilecek gecikme: ${formatTry(correction.penaltyReversedEstimate!)}',
                  ].join(' · '),
                  style: textTheme.bodySmall?.copyWith(
                    color: SpTone.warning.foreground(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              Text(
                correction.reason,
                style: textTheme.bodySmall?.copyWith(color: secondary),
              ),
              if (correction.newDebtorType != null ||
                  correction.newDueDate != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    if (correction.newDebtorType != null)
                      'Yeni borçlu: ${_debtorLabel(correction.newDebtorType!)}',
                    if (correction.newDueDate != null)
                      'Yeni vade: ${dayFmt.format(correction.newDueDate!)}',
                  ].join(' · '),
                  style: textTheme.bodySmall?.copyWith(color: secondary),
                ),
              ],
              if (correction.replacementShares.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Yeni Sorumluluk Payları',
                        style: textTheme.labelMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      for (final (index, share)
                          in correction.replacementShares.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      [
                                        _debtorLabel(share.debtorType),
                                        if (index <
                                                correction.shareNames.length &&
                                            correction
                                                .shareNames[index]
                                                .isNotEmpty)
                                          correction.shareNames[index],
                                        if (share.dueDate != null)
                                          'vade ${dayFmt.format(share.dueDate!)}',
                                      ].join(' · '),
                                      style: textTheme.bodySmall,
                                    ),
                                  ),
                                  Text(
                                    formatTry(
                                      share.amount +
                                          correctionShareLateFee(
                                            correction,
                                            index,
                                          ),
                                    ),
                                    style: textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                correctionShareOwedLine(correction, index),
                                style: textTheme.labelSmall?.copyWith(
                                  color: secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Text(
                [
                  'Talep: ${accessActorLabel(correction.requestedBy)}',
                  if (correction.requestedAt != null)
                    dateFmt.format(correction.requestedAt!.toLocal()),
                  if (correction.isPending)
                    'Onay: site yöneticisi veya bağımsız denetçi',
                ].join(' · '),
                style: textTheme.labelSmall?.copyWith(color: secondary),
              ),
              if (correction.decidedBy != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    'Karar: ${accessActorLabel(correction.decidedBy!)}',
                    if (correction.decidedAt != null)
                      dateFmt.format(correction.decidedAt!.toLocal()),
                    if (correction.decisionNote != null &&
                        correction.decisionNote!.isNotEmpty)
                      correction.decisionNote!,
                  ].join(' · '),
                  style: textTheme.labelSmall?.copyWith(color: secondary),
                ),
              ],
              if (correction.isApproved &&
                  (correction.penaltyReversed != null ||
                      correction.advanceCredited != null ||
                      correction.newDebts.isNotEmpty)) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    if (correction.penaltyReversed != null)
                      'İptal gecikme: ${formatTry(correction.penaltyReversed!)}',
                    if (correction.advanceCredited != null)
                      'Avansa aktarılan: ${formatTry(correction.advanceCredited!)}',
                    if (correction.newDebts.isNotEmpty)
                      'Yeni borç: ${correction.newDebts.map(_debtLabel).join(', ')}',
                    if (correction.newDebts.isNotEmpty &&
                        (correction.penaltyReversed ?? Decimal.zero) >
                            Decimal.zero)
                      'Yeni borç tutarları anaparadır; vadesi geçmiş borca gecikme tazminatı yeniden işler',
                  ].join(' · '),
                  style: textTheme.labelSmall?.copyWith(
                    color: SpTone.success.foreground(context),
                  ),
                ),
              ],
              if (!readOnly && correction.isPending) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (correction.callerCanApprove)
                      SpTonalButton(
                        id: 'correction_approve_${correction.id}',
                        label: 'Onayla',
                        icon: Icons.check_outlined,
                        tone: SpTone.success,
                        onPressed: busy ? null : onApprove,
                      ),
                    SpTonalButton(
                      id: 'correction_reject_${correction.id}',
                      label: correction.callerCanApprove
                          ? 'Reddet'
                          : 'Geri çek',
                      icon: Icons.close_outlined,
                      tone: SpTone.danger,
                      onPressed: busy ? null : onReject,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
