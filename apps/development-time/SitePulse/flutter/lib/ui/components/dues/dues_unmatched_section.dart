import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';

import '../manual_unit_assignment_page.dart';
import '../../features/reconciliation/widgets/reconciliation_reject_flow.dart';

/// Bank transfers not yet matched to a unit, with manual assignment.
class DuesUnmatchedSection extends StatelessWidget {
  final DashboardController controller;
  final List<ReconciliationQueueItem> unmatchedItems;

  const DuesUnmatchedSection({
    super.key,
    required this.controller,
    required this.unmatchedItems,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.lightTextPrimary
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(SpIcons.info, color: AppColors.accentCyan, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Aşağıdaki transferler banka ekstresinde mevcut fakat açıklamada daire veya sakin adı bulunamadığı için otomatik eşleştirilemedi. "Daire Seç & Eşle" butonuna tıklayarak ilgili daireye atayabilirsiniz.',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        if (unmatchedItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: const Center(
              child: Column(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: AppColors.accentGreen,
                    size: 36,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Harika! Eşleşmeyen banka hareketi bulunmuyor.',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Eşleşme bekleyen transfer yok.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          )
        else
          ...unmatchedItems.map(
            (item) => _buildUnmatchedItemCard(context, item),
          ),
      ],
    );
  }

  Widget _buildUnmatchedItemCard(
    BuildContext context,
    ReconciliationQueueItem item,
  ) {
    final isDark = AppColors.isDark(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.accentOrange.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentOrange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Daire Belirlenemedi',
                  style: TextStyle(
                    color: AppColors.warningText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  '${item.transaction.date.day.toString().padLeft(2, '0')}.${item.transaction.date.month.toString().padLeft(2, '0')}.${item.transaction.date.year}',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.transaction.description,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Referans: ${item.transaction.transactionId}',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  formatTry(item.transaction.amount),
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: testId(
              'btn_assign_unmatched_${item.matchId}',
              ElevatedButton.icon(
                onPressed: () => _openManualAssignment(context, item),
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
          ),
          Align(
            alignment: Alignment.centerRight,
            child: testId(
              'btn_reject_unmatched_${item.matchId}',
              TextButton.icon(
                onPressed: () => rejectStatementLine(
                  context,
                  item,
                  controller.rejectReconciliationMatch,
                ),
                icon: const Icon(Icons.block, size: 15),
                label: const Text('Reddet'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.dangerText(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openManualAssignment(
    BuildContext context,
    ReconciliationQueueItem item,
  ) async {
    final result = await Navigator.push<dynamic>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) =>
            ManualUnitAssignmentPage(
              item: item,
              flats: controller.flatsList,
              loadDebtQuote: controller.reconciliationController.debtQuote,
              loadPayerRoles: controller.reconciliationController.payerRoles,
            ),
      ),
    );

    if (result != null) {
      final FlatPaymentStatus selectedFlat = (result is ManualAssignmentResult)
          ? result.flat
          : (result as FlatPaymentStatus);
      final bool sendMsg = (result is ManualAssignmentResult)
          ? result.sendOptionalMessage
          : false;
      final String? msgText = (result is ManualAssignmentResult)
          ? result.optionalMessageText
          : null;
      final bool rememberIban = (result is ManualAssignmentResult)
          ? result.rememberSenderIban
          : true;
      final String? debtorAssignment = (result is ManualAssignmentResult)
          ? result.debtorAssignment
          : null;

      final ok = await controller.assignAndConfirmTransaction(
        item: item,
        block: selectedFlat.block,
        unitNo: selectedFlat.unitNo,
        optionalHostMessage: sendMsg ? msgText : null,
        rememberSenderIban: rememberIban,
        debtorAssignments: {item.matchId: ?debtorAssignment},
      );

      if (context.mounted) {
        if (!ok) {
          SpToast.error(
            context,
            controller.reconciliationController.confirmationError ?? 'Banka işlemi onaylanamadı.',
          );
          return;
        }
        final flatDesc = unitLabel(selectedFlat.block, selectedFlat.unitNo);
        final detail = controller.reconciliationSuccessMessage;
        SpToast.success(
          context,
          detail != null
              ? '${item.transaction.senderName ?? "İşlem"} -> $flatDesc (${selectedFlat.residentLabel}) ile eşleştirildi. $detail'
              : '${item.transaction.senderName ?? "İşlem"} -> $flatDesc (${selectedFlat.residentLabel}) ile eşleştirildi ve onaylandı!',
        );
      }
    }
  }
}
