import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../components/audit_labels.dart';
import '../../components/sp_dialog_pages.dart';
import '../../components/tr_formats.dart';
import '../../design_system/sp_feedback.dart';
import '../widgets/finance_hub_widgets.dart';
import 'adjustment_workflows.dart';

/// Waivers and write-offs waiting for a second person, followed by the decided
/// ones. Both decisions are confirmed first: approval cannot be undone, and a
/// rejection records its reason (#1851).
class AdjustmentApprovals extends StatelessWidget {
  const AdjustmentApprovals({
    super.key,
    required this.items,
    required this.canDecide,
    required this.onDecide,
  });

  final List<AdjustmentItem> items;
  final bool canDecide;
  final Future<void> Function(AdjustmentItem item, bool approve, String? note)
  onDecide;

  static String _flat(AdjustmentItem a) =>
      a.unitLabel.isEmpty ? '' : ' · ${a.unitLabel}';

  static String _liability(AdjustmentItem a) => [
    if (a.debtorName.isNotEmpty) a.debtorName,
    if (a.period.isNotEmpty) a.period,
    if (a.expenseType.isNotEmpty) expenseTypeLabel(a.expenseType),
  ].join(' · ');

  Future<void> _approve(BuildContext context, AdjustmentItem a) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Talep onaylansın mı?',
      message:
          '${adjustmentLabel(a)}${_flat(a)}\n${_liability(a)}\n'
          '${formatTry(a.amount)} borçtan düşülecek. Bu işlem geri alınamaz.',
      confirmLabel: 'Onayla',
      confirmKey: 'adjustment_confirm_approve',
      destructive: true,
    );
    if (confirmed) await onDecide(a, true, null);
  }

  Future<void> _reject(BuildContext context, AdjustmentItem a) async {
    final own = a.isOwnRequest;
    final note = await showSpTextPrompt(
      context: context,
      title: own ? 'Talebi geri çek' : 'Talebi reddet',
      label: own ? 'Geri çekme gerekçesi' : 'Gerekçe',
      submitLabel: own ? 'Geri çek' : 'Reddet',
    );
    if (note != null) await onDecide(a, false, note);
  }

  @override
  Widget build(BuildContext context) {
    final pending = items.where((a) => a.status == 'PENDING').toList();
    final decided = items.where((a) => a.status != 'PENDING').toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    final day = DateFormat('dd.MM.yyyy');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pending.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Text('Onay bekleyen kayıt yok.'),
          ),
        for (final a in pending)
          FinanceHubRow(
            id: 'adjustment_${a.id}',
            title: '${adjustmentLabel(a)}${_flat(a)}',
            subtitle: [
              _liability(a),
              if (a.debtBefore != null && a.debtAfter != null)
                'Borç: ${formatTry(a.debtBefore!)} → ${formatTry(a.debtAfter!)}',
              if (a.kind == AdjustmentKind.penaltyWaiver.code)
                'Talepten sonra işleyen gecikme tazminatı açık kalır.',
              'Onay: site yöneticisi veya bağımsız denetçi',
              '${a.reason} · talep: ${accessActorLabel(a.requestedBy)}',
            ].where((line) => line.isNotEmpty).join('\n'),
            amount: a.amount,
            badge: const SpStatusBadge(
              label: 'Onay bekliyor',
              tone: SpTone.warning,
            ),
            actions: [
              if (canDecide) ...[
                if (a.callerCanApprove)
                  FinanceHubAction(
                    'adjustment_approve_${a.id}',
                    'Onayla',
                    () => _approve(context, a),
                  ),
                FinanceHubAction(
                  'adjustment_reject_${a.id}',
                  a.isOwnRequest ? 'Geri çek' : 'Reddet',
                  () => _reject(context, a),
                ),
              ],
            ],
          ),
        if (decided.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('Karar geçmişi', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
        ],
        for (final a in decided)
          FinanceHubRow(
            id: 'adjustment_${a.id}',
            title: '${adjustmentLabel(a)}${_flat(a)}',
            subtitle: [
              _liability(a),
              [
                if (a.decidedBy != null)
                  'Karar: ${accessActorLabel(a.decidedBy!)}',
                if (a.decidedAt != null) day.format(a.decidedAt!.toLocal()),
                if ((a.decisionNote ?? '').isNotEmpty) a.decisionNote!,
              ].join(' · '),
            ].where((line) => line.isNotEmpty).join('\n'),
            amount: a.amount,
            badge: SpStatusBadge(
              label: a.status == 'APPROVED' ? 'Onaylandı' : 'Reddedildi',
              tone: a.status == 'APPROVED' ? SpTone.success : SpTone.danger,
            ),
          ),
      ],
    );
  }
}
