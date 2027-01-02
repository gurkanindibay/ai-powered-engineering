import 'package:flutter/material.dart';

import 'reconciliation_debt_view.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import '../../../dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'reconciliation_approval_flows.dart';
import 'reconciliation_reject_flow.dart';
import '../../../../testing/test_id.dart';

/// One statement line with its match and the actions available for it.
/// The matcher's note for a transfer equal to the listed balance.
const exactAmountMatchNote = 'Tutar, listelenen borçla birebir eşleşti';

/// Turkish label of a queue row's server status code; never prints the code.
String reconciliationStatusLabel(String status) => switch (status) {
  'ONAY_BEKLIYOR' => 'Onay bekliyor',
  'ONAYLANDI' => 'Onaylandı',
  'ESLESTIRILEMEDI' => 'Eşleştirilemedi',
  'GIDER' => 'Giden / masraf',
  _ => 'Durum bilinmiyor',
};

class ReconciliationQueueItemCard extends StatelessWidget {
  final DashboardController controller;
  final ReconciliationQueueItem item;
  final Set<String> selectedMatchIds;

  /// The page's `setState`: selection changes also redraw its bottom bar.
  final void Function(VoidCallback) update;

  /// The debt on the transfer's value date, late fee included.
  final Future<ReconciliationDebtQuote?>? quote;

  /// Whose debt posting each line settles, by match id.
  final Future<Map<String, ReconciliationPayer>>? payerRoles;

  /// The debtor role the manager chose instead of the sender's.
  final String? movedTo;

  /// Called when the manager moves or resets this row's debtor role.
  final ValueChanged<String?>? onMoveDebtor;

  /// Lines of the same batch that post before this one on the same flat.
  final List<EarlierLine> earlier;

  const ReconciliationQueueItemCard({
    super.key,
    this.quote,
    this.payerRoles,
    this.movedTo,
    this.onMoveDebtor,
    this.earlier = const [],
    required this.controller,
    required this.item,
    required this.selectedMatchIds,
    required this.update,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final txn = item.transaction;
    final names = reconciliationPayerNames(item);
    final isSelected = selectedMatchIds.contains(item.matchId);
    final isApproved = item.isApproved;
    final isUnmatched = item.isUnmatched;
    final isExpense = item.status == 'GIDER';
    final isAlreadyUploaded = item.isAlreadyUploaded;
    final isRejected = item.isRejected;
    final rejectButton = testId(
      'btn_reject_match_${item.matchId}',
      TextButton.icon(
        onPressed: () async {
          final rejected = await rejectStatementLine(
            context,
            item,
            controller.rejectReconciliationMatch,
            selectedMatchIds: selectedMatchIds,
          );
          if (rejected) update(() {});
        },
        icon: const Icon(Icons.block, size: 15),
        label: const Text('Reddet'),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.dangerText(context),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
        ),
      ),
    );

    // A row still waiting for approval is checked against the quoted debt.
    final quotedUnitId =
        isApproved || isRejected || isExpense || isUnmatched || isAlreadyUploaded
        ? null
        : (item.assignedUnitId ?? item.matchedUnitId);
    final debtQuote = quotedUnitId == null ? null : quote;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isApproved
              ? AppColors.accentGreen
              : (isAlreadyUploaded
                    ? Colors.blueAccent
                    : (isUnmatched
                          ? AppColors.accentOrange.withValues(alpha: 0.6)
                          : (isSelected
                                ? AppColors.accentCyan
                                : AppColors.border(context)))),
          width: isApproved || isSelected || isUnmatched || isAlreadyUploaded
              ? 1.5
              : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Badges & Checkbox
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isAlreadyUploaded
                            ? Colors.blue.withValues(alpha: 0.15)
                            : (item.confidenceScore == 100 ||
                                      item.assignedUnitId != null
                                  ? AppColors.accentGreen.withValues(
                                      alpha: 0.15,
                                    )
                                  : (isUnmatched
                                        ? AppColors.accentOrange.withValues(
                                            alpha: 0.2,
                                          )
                                        : AppColors.accentOrange.withValues(
                                            alpha: 0.15,
                                          ))),
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                      ),
                      child: Text(
                        isAlreadyUploaded
                            ? 'Daha Önce İşlendi'
                            : (item.assignedUnitId != null
                                  ? 'Elle eşleştirildi'
                                  : (isUnmatched
                                        ? 'Daire Bulunamadı'
                                        : '%${item.confidenceScore} Güven')),
                        style: TextStyle(
                          color: isAlreadyUploaded
                              ? Colors.blueAccent
                              : (item.confidenceScore == 100 ||
                                        item.assignedUnitId != null
                                    ? AppColors.successText(context)
                                    : (isUnmatched
                                          ? AppColors.warningText(context)
                                          : AppColors.warningText(context))),
                          fontSize: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .fontSize,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SpStatusBadge(
                      label: isRejected
                          ? 'REDDEDİLDİ'
                          : isAlreadyUploaded
                          ? 'ZATEN YÜKLENDİ'
                          : (isExpense
                                ? 'GİDEN / MASRAF'
                                : (isUnmatched
                                      ? 'Eşleştirilemedi'
                                      : reconciliationStatusLabel(item.status))),
                      tone: isRejected
                          ? SpTone.danger
                          : isApproved
                          ? SpTone.success
                          : (isAlreadyUploaded
                                ? SpTone.info
                                : (isExpense
                                      ? SpTone.neutral
                                      : (isUnmatched
                                            ? SpTone.warning
                                            : SpTone.info))),
                    ),
                  ],
                ),
              ),
              if (!isApproved &&
                  !isRejected &&
                  !isExpense &&
                  !isUnmatched &&
                  !isAlreadyUploaded)
                Checkbox(
                  semanticLabel: '${item.matchedUnitDesc}, ${formatTry(txn.amount)}',
                  value: isSelected,
                  activeColor: AppColors.accentCyan,
                  onChanged: (val) {
                    update(() {
                      if (val == true) {
                        selectedMatchIds.add(item.matchId);
                      } else {
                        selectedMatchIds.remove(item.matchId);
                      }
                    });
                  },
                )
              else if (isApproved)
                const Icon(
                  Icons.check_circle,
                  color: AppColors.accentGreen,
                  size: 22,
                )
              else if (isAlreadyUploaded)
                Tooltip(
                  message: 'Bu banka işlemi daha önce zaten yüklendi / onaylandı. Mükerrer işleme alınamaz.',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.history, color: Colors.blueAccent, size: 16),
                        SizedBox(width: 4),
                        Text(
                          'Mükerrer Kayıt',
                          style: TextStyle(
                            color: Colors.blueAccent,
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodySmall!
                                .fontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 8),

          // Narrative / Description
          Text(
            item.transaction.description,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 10),

          // Matched Details
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 2,
                      children: [
                        Icon(
                          isUnmatched
                              ? Icons.home_work_outlined
                              : Icons.apartment,
                          size: 14,
                          color: isUnmatched
                              ? AppColors.accentOrange
                              : AppColors.accentCyan,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.matchedUnitDesc,
                          style: TextStyle(
                            color: isUnmatched
                                ? AppColors.warningText(context)
                                : AppColors.primaryText(context),
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (names.payer != null) ...[
                          Text(
                            ' • ${names.payer}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .fontSize,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (names.occupant != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Daire sakini: ${names.occupant}',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodySmall!
                                .fontSize,
                          ),
                        ),
                      ),
                    if (item.notes != null)
                      FutureBuilder<ReconciliationDebtQuote?>(
                        future: debtQuote,
                        builder: (context, snapshot) {
                          final debtors =
                              snapshot.data?.forUnit(quotedUnitId ?? '') ??
                              const [];
                          // The listed balance can leave out a late fee.
                          if (item.notes == exactAmountMatchNote &&
                              debtors.isNotEmpty &&
                              !debtors.any(
                                (debtor) => debtor.total == txn.amount,
                              )) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                        item.notes!,
                        style: TextStyle(
                          color: isAlreadyUploaded
                              ? Colors.blueAccent
                              : (isUnmatched
                                    ? AppColors.warningText(context)
                                    : AppColors.successText(context)),
                          fontSize: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .fontSize,
                        ),
                      ),
                          );
                        },
                      ),
                    if (debtQuote != null)
                      MatchedDebtPanel(
                        quote: debtQuote,
                        earlier: earlier,
                        unitId: quotedUnitId!,
                        paying: txn.amount,
                        matchId: item.matchId,
                        payerRoles: payerRoles,
                        movedTo: movedTo,
                        onMove: onMoveDebtor,
                        actionIdPrefix: 'queue_apply_other_',
                        estimate: (owed) => Text(
                          'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatTry(item.transaction.amount),
                  style: TextStyle(
                    color: isExpense
                        ? AppColors.dangerText(context)
                        : AppColors.textPrimary(context),
                    fontSize: Theme.of(context).textTheme.bodyLarge!.fontSize,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          // Action Buttons: Manual Unit Assignment & Edit
          if (isRejected) ...[
            const SizedBox(height: 8),
            Text(
              'Ret gerekçesi: ${item.notes ?? '-'}',
              style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
            ),
          ] else if (isUnmatched) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => openManualAssignment(
                  context,
                  controller,
                  selectedMatchIds,
                  update,
                  item,
                ),
                icon: const Icon(Icons.add_home_work_outlined, size: 16),
                label: const Text('Daire Seç & Eşle'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.warningFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
              ),
            ),
            Align(alignment: Alignment.centerRight, child: rejectButton),
          ] else if (!isApproved && !isExpense && !isAlreadyUploaded) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                rejectButton,
                if (item.matchedUnitNumber != null) ...[
                  TextButton.icon(
                    onPressed: () => showSingleItemConfirmationDialog(
                      context,
                      controller,
                      selectedMatchIds,
                      update,
                      item,
                      quote: debtQuote,
                      payerRoles: payerRoles,
                      initialDebtorAssignment: movedTo,
                      onDebtorAssignmentChanged: onMoveDebtor,
                    ),
                    icon: const Icon(
                      Icons.check_circle_outline,
                      size: 15,
                      color: AppColors.accentGreen,
                    ),
                    label: Text(
                      'Eşleşmeyi Onayla',
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: Theme.of(context)
                            .textTheme
                            .bodySmall!
                            .fontSize,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                TextButton.icon(
                  onPressed: () => openManualAssignment(
                    context,
                    controller,
                    selectedMatchIds,
                    update,
                    item,
                  ),
                  icon: const Icon(
                    Icons.edit_note,
                    size: 15,
                    color: AppColors.accentCyan,
                  ),
                  label: Text(
                    'Daireyi Değiştir',
                    style: TextStyle(
                      color: AppColors.primaryText(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
