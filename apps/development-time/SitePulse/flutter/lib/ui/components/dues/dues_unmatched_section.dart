import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../features/reconciliation/widgets/reconciliation_reject_flow.dart';

/// Bank transfers not yet matched to a unit. The flat chooser opens inline in
/// the same card, so a row is assigned without leaving the list or confirming
/// on a second page (#2261 UX7-14).
class DuesUnmatchedSection extends StatefulWidget {
  final DashboardController controller;
  final List<ReconciliationQueueItem> unmatchedItems;

  const DuesUnmatchedSection({
    super.key,
    required this.controller,
    required this.unmatchedItems,
  });

  @override
  State<DuesUnmatchedSection> createState() => _DuesUnmatchedSectionState();
}

class _DuesUnmatchedSectionState extends State<DuesUnmatchedSection> {
  String? _expandedMatchId;
  String _query = '';
  String? _assigningId;

  bool _matches(FlatPaymentStatus flat) {
    final query = foldTurkish(_query.trim());
    if (query.isEmpty) return true;
    return [
      flat.flatDesc,
      flat.ownerName,
      flat.residentName,
      ...flat.registeredPayerNames,
    ].any((value) => foldTurkish(value).contains(query));
  }

  Future<void> _assign(
    ReconciliationQueueItem item,
    FlatPaymentStatus flat,
  ) async {
    if (_assigningId != null) return;
    setState(() => _assigningId = item.matchId);
    try {
      final ok = await widget.controller.assignAndConfirmTransaction(
        item: item,
        block: flat.block,
        unitNo: flat.unitNo,
      );
      if (!mounted) return;
      if (!ok) {
        SpToast.error(
          context,
          widget.controller.reconciliationController.confirmationError ??
              'Banka işlemi onaylanamadı.',
        );
        return;
      }
      final flatDesc = unitLabel(flat.block, flat.unitNo);
      final detail = widget.controller.reconciliationSuccessMessage;
      SpToast.success(
        context,
        detail != null
            ? '$flatDesc (${flat.residentLabel}) ile eşleştirildi. $detail'
            : '$flatDesc (${flat.residentLabel}) ile eşleştirildi ve onaylandı!',
      );
      setState(() {
        _expandedMatchId = null;
        _query = '';
      });
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _assigningId = null);
    }
  }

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
                  'Aşağıdaki transferler banka ekstresinde mevcut fakat açıklamada daire veya sakin adı bulunamadığı için otomatik eşleştirilemedi. Listeden ilgili daireye dokunarak doğrudan atayabilirsiniz.',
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
        if (widget.unmatchedItems.isEmpty)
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
          for (final item in widget.unmatchedItems)
            _buildUnmatchedItemCard(context, item),
      ],
    );
  }

  Widget _buildUnmatchedItemCard(
    BuildContext context,
    ReconciliationQueueItem item,
  ) {
    final isDark = AppColors.isDark(context);
    final expanded = _expandedMatchId == item.matchId;
    final flats = widget.controller.flatsList.where(_matches).toList();
    final busy = _assigningId == item.matchId;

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
                key: Key('btn_assign_unmatched_${item.matchId}'),
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _expandedMatchId = expanded ? null : item.matchId;
                        _query = '';
                      }),
                icon: const Icon(Icons.add_home_work_outlined, size: 16),
                label: Text(
                  expanded ? 'Daire listesini kapat' : 'Daire Seç & Eşle',
                ),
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
          if (expanded) ...[
            const SizedBox(height: 10),
            testId(
              'unmatched_flat_search_${item.matchId}',
              TextField(
                key: Key('unmatched_flat_search_${item.matchId}'),
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  labelText: 'Daire ara',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 6),
            if (flats.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Aramaya uyan daire yok.'),
              )
            else
              Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (final flat in flats)
                      testId(
                        'unmatched_flat_${item.matchId}_${flat.id}',
                        ListTile(
                          key: Key(
                            'unmatched_flat_${item.matchId}_${flat.id}',
                          ),
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.home,
                            color: AppColors.accentCyan,
                          ),
                          title: Text(flat.flatDesc),
                          subtitle: Text(flat.residentLabel),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: busy ? null : () => _assign(item, flat),
                        ),
                      ),
                  ],
                ),
              ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: testId(
              'btn_reject_unmatched_${item.matchId}',
              TextButton.icon(
                onPressed: () => rejectStatementLine(
                  context,
                  item,
                  widget.controller.rejectReconciliationMatch,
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
}
