import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Match analysis of the loaded statement, with the filter for the queue below.
class ReconciliationReportSection extends StatelessWidget {
  final List<ReconciliationQueueItem> queue;
  final String filterStatus;
  final ValueChanged<String> onFilterChanged;

  const ReconciliationReportSection({
    super.key,
    required this.queue,
    required this.filterStatus,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final matchedItems = queue.where((q) => q.isApprovable).toList();
    final unmatchedItems = queue.where((q) => q.isUnmatched).toList();
    final approvedItems = queue.where((q) => q.status == 'ONAYLANDI').toList();
    final expenseItems = queue.where((q) => q.status == 'GIDER').toList();
    final alreadyUploadedItems = queue
        .where((q) => q.isAlreadyUploaded)
        .toList();

    final rejectedCount = queue.where((q) => q.isRejected).length;

    final matchedCount = matchedItems.length + approvedItems.length;
    final unmatchedCount = unmatchedItems.length;
    final expenseCount = expenseItems.length;
    final alreadyUploadedCount = alreadyUploadedItems.length;

    final matchedTotal = queue
        .where((q) => q.isApprovable || q.status == 'ONAYLANDI')
        .fold<Decimal>(Decimal.zero, (sum, i) => sum + i.transaction.amount);

    final alreadyUploadedTotal = alreadyUploadedItems.fold<Decimal>(
      Decimal.zero,
      (sum, i) => sum + i.transaction.amount,
    );

    final unmatchedTotal = unmatchedItems.fold<Decimal>(
      Decimal.zero,
      (sum, i) => sum + i.transaction.amount,
    );

    final expenseTotal = expenseItems.fold<Decimal>(
      Decimal.zero,
      (sum, i) => sum + i.transaction.amount,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 4. Ara Adım: Eşleştirme Analiz Raporu & Filtreleme (Intermediate Step)
        if (queue.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.analytics_outlined,
                      color: AppColors.accentCyan,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Eşleştirme Analiz Raporu (Ara Adım)',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: Theme.of(context)
                            .textTheme
                            .bodyMedium!
                            .fontSize,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 650;
                    if (isNarrow) {
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _buildMetricCard(
                              context,
                              title: 'Eşleşen Daireler',
                              count: matchedCount,
                              amount: matchedTotal,
                              color: AppColors.accentGreen,
                              icon: Icons.check_circle_outline,
                            ),
                          ),
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _buildMetricCard(
                              context,
                              title: 'Zaten Yüklenmiş',
                              count: alreadyUploadedCount,
                              amount: alreadyUploadedTotal,
                              color: Colors.blue,
                              icon: Icons.verified_outlined,
                            ),
                          ),
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _buildMetricCard(
                              context,
                              title: 'Eşleşemeyen',
                              count: unmatchedCount,
                              amount: unmatchedTotal,
                              color: AppColors.accentOrange,
                              icon: Icons.help_outline,
                            ),
                          ),
                          SizedBox(
                            width: (constraints.maxWidth - 8) / 2,
                            child: _buildMetricCard(
                              context,
                              title: 'Gider / Masraf',
                              count: expenseCount,
                              amount: expenseTotal,
                              color: Colors.blueGrey,
                              icon: Icons.receipt_long,
                            ),
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(
                          child: _buildMetricCard(
                            context,
                            title: 'Eşleşen Daireler',
                            count: matchedCount,
                            amount: matchedTotal,
                            color: AppColors.accentGreen,
                            icon: Icons.check_circle_outline,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricCard(
                            context,
                            title: 'Zaten Yüklenmiş',
                            count: alreadyUploadedCount,
                            amount: alreadyUploadedTotal,
                            color: Colors.blue,
                            icon: Icons.verified_outlined,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricCard(
                            context,
                            title: 'Eşleşemeyen',
                            count: unmatchedCount,
                            amount: unmatchedTotal,
                            color: AppColors.accentOrange,
                            icon: Icons.help_outline,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildMetricCard(
                            context,
                            title: 'Gider / Masraf',
                            count: expenseCount,
                            amount: expenseTotal,
                            color: Colors.blueGrey,
                            icon: Icons.receipt_long,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (alreadyUploadedCount > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.blue.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified,
                          color: Colors.blue,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$alreadyUploadedCount banka işlemi daha önce zaten yüklendiği / onaylandığı için mükerrer tahsilatı önlemek amacıyla onaya sunulmadı.',
                            style: TextStyle(
                              color: Colors.blue,
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .fontSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (unmatchedCount > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentOrange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.accentOrange.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.accentOrange,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$unmatchedCount işlem daire ile eşleşmedi. Aşağıdaki "Daire Seç & Eşle" butonundan ilgili daireyi belirleyin.',
                            style: TextStyle(
                              color: AppColors.warningText(context),
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .fontSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                // Filter Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterTab(context, 'Tümü (${queue.length})', 'ALL'),
                      const SizedBox(width: 8),
                      _buildFilterTab(
                        context,
                        'Eşleşenler ($matchedCount)',
                        'MATCHED',
                      ),
                      const SizedBox(width: 8),
                      _buildFilterTab(
                        context,
                        'Zaten Yüklenenler ($alreadyUploadedCount)',
                        'ALREADY_UPLOADED',
                      ),
                      const SizedBox(width: 8),
                      _buildFilterTab(
                        context,
                        'Eşleşmeyenler ($unmatchedCount)',
                        'UNMATCHED',
                      ),
                      const SizedBox(width: 8),
                      _buildFilterTab(
                        context,
                        'Giderler ($expenseCount)',
                        'GIDER',
                      ),
                      const SizedBox(width: 8),
                      _buildFilterTab(
                        context,
                        'Reddedilenler ($rejectedCount)',
                        'REJECTED',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
      ],
    );
  }

  Widget _buildMetricCard(
    BuildContext context, {
    required String title,
    required int count,
    required Decimal amount,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$count İşlem',
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            formatTry(amount),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTab(BuildContext context, String label, String filterKey) {
    final isSelected = filterStatus == filterKey;
    return selectableSemantics(
      selected: isSelected,
      child: InkWell(
        onTap: () {
          onFilterChanged(filterKey);
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.accentCyan
                : AppColors.surface(context),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? AppColors.accentCyan
                  : AppColors.border(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? Colors.white : AppColors.textPrimary(context),
              fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
